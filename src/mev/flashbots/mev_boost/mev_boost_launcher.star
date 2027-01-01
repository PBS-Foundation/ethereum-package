shared_utils = import_module("../../../shared_utils/shared_utils.star")
mev_boost_context_module = import_module("../mev_boost/mev_boost_context.star")
keystores = import_module("../../../prelaunch_data_generator/validator_keystores/validator_keystore_generator.star")
constants = import_module("../../../package_io/constants.star")

FLASHBOTS_MEV_BOOST_PROTOCOL = "TCP"

USED_PORTS = {
    "http": shared_utils.new_port_spec(
        constants.MEV_BOOST_PORT, shared_utils.TCP_PROTOCOL, wait="5s"
    )
}

NETWORK_ID_TO_NAME = {
    "1": "mainnet",
    "11155111": "sepolia",
    "560048": "hoodi",
}

# The min/max CPU/memory that mev-boost can use
MIN_CPU = 10
MAX_CPU = 500
MIN_MEMORY = 16
MAX_MEMORY = 256


def prepare_helix_routes(plan, participants, delegated, docker_cache_params):
    delegates = {}
    for index, participant in enumerate(participants):
        if participant.validator_count == 0:
            continue
        if (
            participant.vc_type != constants.VC_TYPE.prysm
            or not participant.use_separate_vc
        ):
            if delegated:
                fail("Helix delegated auth requires a separate Prysm validator client")
            continue

        args = participant.vc_extra_params
        manual = [
            arg for arg in args if arg.split("=")[0] in ("--builder-urls", "-builder-urls")
        ]
        if manual:
            if not delegated:
                continue
            fail("Remove --builder-urls from vc_extra_params when enabling delegated auth")

        index_str = shared_utils.zfill_custom(index + 1, len(str(len(participants))))
        # Direct authentication uses the bytes of the Helix hostname.
        auth_data = "0x68656c69782d72656c6179"
        if delegated:
            key = plan.run_sh(
                name="generate-mev-boost-delegate-" + index_str,
                image=shared_utils.docker_cache_image_calc(
                    docker_cache_params, keystores.ETH_VAL_TOOLS_IMAGE
                ),
                run="""set -eu
umask 077
tool=/app/eth2-val-tools
mnemonic=$("$tool" mnemonic)
"$tool" keystores --log-level error --source-mnemonic "$mnemonic" --source-min 0 --source-max 1 --out-loc /keys >/dev/null
mkdir /delegate
set -- /keys/secrets/0x*
pubkey=$(basename "$1")
cp "/keys/keys/$pubkey/voting-keystore.json" /delegate/keystore.json
cp "$1" /delegate/password
printf '%s' "$pubkey"
""".strip(),
                store=[StoreSpec(src="/delegate", name="mev-boost-delegate-" + index_str)],
                wait=None,
            )
            delegates[index] = key
            auth_data = key.output
        args.append(
            "--builder-urls=http://{0}:{1}#{2}".format(
                service_name(index_str, participant), constants.MEV_BOOST_PORT, auth_data
            )
        )
    return delegates


def service_name(index_str, participant):
    return "{0}-{1}-{2}-{3}".format(
        constants.MEV_BOOST_SERVICE_NAME_PREFIX,
        index_str,
        participant.cl_type,
        participant.el_type,
    )


def launch(
    plan,
    mev_boost_launcher,
    service_name,
    genesis_timestamp,
    mev_boost_image,
    mev_boost_args,
    participant,
    seconds_per_slot,
    port_publisher,
    index,
    global_node_selectors,
    global_tolerations,
):
    public_ports = shared_utils.get_mev_public_port(
        port_publisher,
        constants.HTTP_PORT_ID,
        index,
        0,
    )

    tolerations = shared_utils.get_tolerations(global_tolerations=global_tolerations)

    config = get_config(
        plan,
        mev_boost_launcher,
        genesis_timestamp,
        mev_boost_image,
        mev_boost_args,
        global_node_selectors,
        tolerations,
        participant,
        seconds_per_slot,
        public_ports,
        index,
    )

    mev_boost_service = plan.add_service(service_name, config)

    return (
        mev_boost_context_module.new_mev_boost_context(
            mev_boost_service.name, constants.MEV_BOOST_PORT
        ),
    )


def get_config(
    plan,
    mev_boost_launcher,
    genesis_timestamp,
    mev_boost_image,
    mev_boost_args,
    node_selectors,
    tolerations,
    participant,
    seconds_per_slot,
    public_ports,
    participant_index,
):
    command = mev_boost_args

    # Keep the same relay IDs for direct and delegated requests.
    relay_urls = []
    for idx, endpoint in enumerate(mev_boost_launcher.relay_end_points):
        relay_url = "{0}?id={1}-{2}-relay{3}".format(
            endpoint,
            participant.cl_type,
            participant.el_type,
            idx,
        )
        relay_urls.append(relay_url)
    files = {}
    env_vars = {
        "GENESIS_FORK_VERSION": constants.GENESIS_FORK_VERSION,
        "GENESIS_TIMESTAMP": "{0}".format(genesis_timestamp),
        "BOOST_LISTEN_ADDR": "0.0.0.0:{0}".format(constants.MEV_BOOST_PORT),
        "SKIP_RELAY_SIGNATURE_CHECK": "1",
        "SLOT_SEC": str(seconds_per_slot),
    }
    delegate = mev_boost_launcher.delegate
    if delegate == None:
        env_vars["RELAYS"] = ",".join(relay_urls)
    else:
        files["/delegate"] = delegate.files_artifacts[0]
        files["/mev-boost-config"] = plan.render_templates(
            {
                "config.yaml": shared_utils.new_template_and_data(
                    """delegate_key:
  pubkey: "{{ .Pubkey }}"
  keystore: /delegate/keystore.json
  password: /delegate/password
relays:
{{ range .Relays }}  - url: "{{ . }}"
{{ if $.TimingGames }}    enable_timing_games: true
    target_first_request_ms: {{ $.TargetFirstRequestMs }}
    frequency_get_header_ms: {{ $.FrequencyGetHeaderMs }}
{{ end }}
{{ end }}""",
                    {
                        "Pubkey": delegate.output,
                        "Relays": relay_urls,
                        "TimingGames": mev_boost_launcher.timing_games,
                        "TargetFirstRequestMs": mev_boost_launcher.target_first_request_ms,
                        "FrequencyGetHeaderMs": mev_boost_launcher.frequency_get_header_ms,
                    },
                ),
            },
            "mev-boost-config-" + str(participant_index + 1),
        )
        command = command + ["--config=/mev-boost-config/config.yaml"]

    return ServiceConfig(
        image=mev_boost_image,
        ports=USED_PORTS,
        public_ports=public_ports,
        cmd=command,
        files=files,
        env_vars=env_vars,
        min_cpu=MIN_CPU,
        max_cpu=MAX_CPU,
        min_memory=MIN_MEMORY,
        max_memory=MAX_MEMORY,
        node_selectors=node_selectors,
        tolerations=tolerations,
        labels=shared_utils.label_maker(
            client="mev-boost",
            client_type="mev",
            image=mev_boost_image[-constants.MAX_LABEL_LENGTH :],
            connected_client="{0}-{1}".format(participant.cl_type, participant.el_type),
            extra_labels={constants.NODE_INDEX_LABEL_KEY: str(participant_index + 1)},
            supernode=participant.supernode,
        ),
    )


def new_mev_boost_launcher(
    should_check_relay,
    relay_end_points,
    delegate,
    timing_games,
    target_first_request_ms,
    frequency_get_header_ms,
):
    return struct(
        should_check_relay=should_check_relay,
        relay_end_points=relay_end_points,
        delegate=delegate,
        timing_games=timing_games,
        target_first_request_ms=target_first_request_ms,
        frequency_get_header_ms=frequency_get_header_ms,
    )
