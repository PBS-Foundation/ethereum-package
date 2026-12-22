# Examples

Please find the example configurations in the [../.github/tests](../.github/tests) directory.

## Gloas with Helix and MEV-Boost

From this checkout, use [network_params.yaml](gloas-helix/network_params.yaml):

```sh
kurtosis run --enclave gloas-helix . --args-file examples/gloas-helix/network_params.yaml
```

Prysm runs the validators with Geth and MEV-Boost 1.13a1. The package adds a
dedicated Lighthouse beacon node without validators. Its execution client is
the ethrex instance embedded in Helix Builder, which also simulates submissions
for the Helix relay. No separate Reth or Buildoor service is needed.

This example uses direct authentication. Prysm needs one entry per connected
relay in `--builder-urls`, repeating the same MEV-Boost URL with each relay's
hex-encoded hostname after `#0x`. Here the only relay is `helix-relay`.
The native launcher supports a single Helix relay at Gloas genesis and uses
the default genesis builder at index 0 as its relay identity. All keys and
credentials are public test fixtures. Use only on an isolated devnet.
