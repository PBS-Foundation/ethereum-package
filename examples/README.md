# Examples

Please find the example configurations in the [../.github/tests](../.github/tests) directory.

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
