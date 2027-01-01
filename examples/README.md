# Examples

Please find the example configurations in the [../.github/tests](../.github/tests) directory.

## Gloas with Helix and Buildoor behind MEV-Boost

The [two-endpoint example](gloas-helix-buildoor/network_params.yaml) combines
`mev_type: helix`, `mev_params.mev_boost_delegated_auth: true` and `buildoor`
in `additional_services`. Leave `run_multiple_relays` off: that option selects
Flashbots and Helix. Use an isolated Docker devnet with the default builder mnemonic.

| Participant | Clients | Role |
| --- | --- | --- |
| 1 | Prysm/Geth | 128 validators, one MEV-Boost URL and delegate pubkey |
| 2 | Lighthouse/Geth | Buildoor Builder API, genesis builder 1, no validators |
| 3 (automatic) | Lighthouse/Helix Builder with ethrex | Helix relay and builder, genesis relay index 0, no validators |

Build both images on the Docker host Kurtosis uses. The pins are from
[MEV-Boost PR #923](https://github.com/PBS-Foundation/mev-boost/pull/923)
and [Buildoor delegated request auth](https://github.com/PBS-Foundation/buildoor/tree/feat/delegated-request-auth).
Run from the package root:

```sh
docker build -t mev-boost:pr923-a68c045 https://github.com/bharath-123/mev-boost.git#a68c0453446525ba2fa1f5f313beac833bb1bba5
docker build -t buildoor:delegated-a1b31e6 https://github.com/PBS-Foundation/buildoor.git#a1b31e6f6d2803c172c17ca5485e926d131fa4df
kurtosis run --enclave gloas-multi . --args-file examples/gloas-helix-buildoor/network_params.yaml
```

Buildoor requires authenticated requests and has P2P bidding disabled. MEV-Boost
signs separately for `helix-relay:4040` and `buildoor-lighthouse-geth-2:8080`.
Allow time for finalization and builder activation, then follow the three services:

```sh
kurtosis service logs -f gloas-multi mev-boost-1-prysm-geth helix-relay buildoor-lighthouse-geth-2 --regex-match 'best delegated bid|bid received|validated getExecutionPayloadBid|SignedRequestAuth verified'
```

Check for `delegated=true` on both services. For a single slot and parent,
look for `bid received` with both `builderIndex=0` and `builderIndex=1`.
`best delegated bid` identifies the selected `relay`, `blockHash` and
`rankingValueGwei`. A winner alone does not prove that both returned bids.
Compare the hash with the canonical execution payload to verify inclusion.

### Timing-games variant

The [timing-games example](gloas-helix-buildoor/network_params_timing_games.yaml)
uses MEV-Boost PR #923 at `c08ea3a` and enables polling of both relays. Build
the image on the Docker host, and use this package checkout (the timing-game
parameters are not in the older published package branch):

```sh
docker build -t mev-boost:pr923-c08ea3a https://github.com/PBS-Foundation/mev-boost.git#c08ea3ad77fca8359e4a6d3abc7304a98e180df7
kurtosis run --enclave gloas-timing . --args-file examples/gloas-helix-buildoor/network_params_timing_games.yaml
```

`mev_boost_timing_games` defaults to `false`. When enabled alongside delegated
auth, the package adds `enable_timing_games`, `target_first_request_ms` and
`frequency_get_header_ms` to each generated MEV-Boost relay config entry. The
example targets its first request at 500 ms into the slot and repeats every
250 ms until the bid deadline (normally 2000 ms into the slot). Set
the flag to `false` to compare against one request per relay. This option
does not configure Prysm's request timing or guarantee a builder bid; check
MEV-Boost and relay logs after finalization and builder activation.

## Gloas with Helix and MEV-Boost

The [example](gloas-helix/network_params.yaml) enables delegated authentication.
Build the local image from [MEV-Boost PR #4](https://github.com/bharath-123/mev-boost/pull/4)
on the Docker host that runs Kurtosis. The `delegated-auth` base branch at
`57357c3` loads keys but lacks the PR's request routing.

```sh
docker build -t mev-boost:pr4-36bc5ea https://github.com/bharath-123/mev-boost.git#36bc5ea70fa829de7958d6e599837f02a9369c1c
kurtosis run --enclave gloas-helix . --args-file examples/gloas-helix/network_params.yaml
```

Prysm runs the validators with Geth and MEV-Boost. The package adds a
dedicated Lighthouse beacon node without validators. Its execution client is
the ethrex instance embedded in Helix Builder, which also simulates submissions
for the Helix relay. No separate Reth or Buildoor service is needed.

With `mev_params.mev_boost_delegated_auth: true`, each MEV-Boost instance gets
a fresh, unfunded BLS key. The package mounts its EIP-2335 keystore and password
file only on that instance and configures Helix as its relay. Prysm receives
one `--builder-urls` entry with the MEV-Boost URL and `#0x<delegate pubkey>`.
Leave `--builder-urls` out of `vc_extra_params` in this mode.

Set the option to `false` (the default) for a direct control with the same
image. Prysm then signs for `helix-relay` instead, unless you provide your own
`--builder-urls`. No delegate files are generated. The direct mode also works
with `pbsfndn/mev-boost:1.13a1`.

The relay uses genesis builder index 0 in both modes. Use an isolated devnet:
the enclave stores the delegate keystore and password together as an artifact.
