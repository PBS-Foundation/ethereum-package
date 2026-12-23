constants = import_module("../../package_io/constants.star")
genesis_constants = import_module("../../prelaunch_data_generator/genesis_constants/genesis_constants.star")
el_context = import_module("../../el/el_context.star")
lighthouse = import_module("../../cl/lighthouse/lighthouse_launcher.star")
shared_utils = import_module("../../shared_utils/shared_utils.star")

RPC_PORT = 8545
WS_PORT = 8546
ENGINE_PORT = 8551
SSZ_PORT = 8552
BUILDER_API_KEY = "kurtosis-devnet"


def get_config(
    plan,
    launcher,
    participant,
    service_name,
    existing_el_clients,
    cl_client_name,
    global_log_level,
    persistent,
    tolerations,
    node_selectors,
    port_publisher,
    participant_index,
    network_params,
    extra_files_artifacts,
    bootnodoor_el_enr=None,
    el_binary_artifact=None,
    otel_otlp_grpc_url=None,
):
    # The builder is appended last, so its index needs no zero padding.
    beacon = "cl-{0}-{1}-{2}".format(participant_index + 1, cl_client_name, participant.el_type)
    port = lighthouse.BEACON_HTTP_PORT_NUM
    config = plan.render_templates({
        "sim.yaml": shared_utils.new_template_and_data(
            "ssz_addr: '0.0.0.0:{0}'".format(SSZ_PORT), {}
        ),
        "build.yaml": shared_utils.new_template_and_data(
            """relay_url: http://helix-relay:4040
beacon_url: http://{0}:{1}
api_key: {2}
extra_data: helix-gloas
""".format(beacon, port, BUILDER_API_KEY), {}
        ),
    }, "helix-builder-config")

    # Helix needs the beacon API for its signing domain. Let the EL stage
    # finish before opening ports so the package can start Lighthouse.
    return ServiceConfig(
        image=participant.el_image,
        files={
            constants.GENESIS_DATA_MOUNTPOINT_ON_CLIENTS: launcher.el_cl_genesis_data.files_artifact_uuid,
            constants.JWT_MOUNTPOINT_ON_CLIENTS: launcher.jwt_file,
            "/helix": config,
        },
        ports={
            constants.RPC_PORT_ID: PortSpec(number=RPC_PORT, wait=None),
            constants.ENGINE_RPC_PORT_ID: PortSpec(number=ENGINE_PORT, wait=None),
            constants.WS_PORT_ID: PortSpec(number=WS_PORT, wait=None),
            "ssz": PortSpec(number=SSZ_PORT, wait=None),
        },
        entrypoint=["/bin/bash", "-c"],
        cmd=[
            'until echo > /dev/tcp/{0}/{1} 2>/dev/null; do sleep 1; done; exec /app/helix-builder "$@"'.format(beacon, port),
            "helix-builder",
            "--network", constants.GENESIS_JSON_MOUNT_PATH_ON_CONTAINER,
            "--datadir", "/data/helix",
            "--p2p.disabled",
            "--syncmode=full",
            "--http.addr", "0.0.0.0",
            "--ws.enabled",
            "--authrpc.addr", "0.0.0.0",
            "--authrpc.jwtsecret", constants.JWT_MOUNT_PATH_ON_CONTAINER,
            "--sim.config", "/helix/sim.yaml",
            "--build.config", "/helix/build.yaml",
        ] + participant.el_extra_params,
        env_vars={
            "BUILDER_BLS_KEY": constants.DEFAULT_MEV_SECRET_KEY,
            "BUILDER_PAYOUT_KEY": genesis_constants.PRE_FUNDED_ACCOUNTS[1].private_key,
        },
        tolerations=tolerations,
        node_selectors=node_selectors,
    )


def get_el_context(plan, service_name, service, launcher):
    return el_context.new_el_context(
        client_name=constants.EL_TYPE.helix_builder,
        enode="",
        dns_name=service.name,
        rpc_port_num=RPC_PORT,
        ws_port_num=WS_PORT,
        engine_rpc_port_num=ENGINE_PORT,
        rpc_http_url="http://{0}:{1}".format(service.name, RPC_PORT),
        ws_url="ws://{0}:{1}".format(service.name, WS_PORT),
        service_name=service_name,
        el_metrics_info=[],
        ip_addr=service.ip_address,
    )
