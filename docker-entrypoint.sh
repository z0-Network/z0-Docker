#!/bin/sh
# Roles: node (default), wallet-rpc, explorer, wallet <args>, health, or any command.
set -eu

network=${Z0_NETWORK:-main}
data=/data
node_dir=${Z0_NODE_DATA:-/node}
node_url=${Z0_NODE_URL:-http://z0d:9930}

# Main seeds, pinned by fingerprint, come from the release archive. The node keeps them as a
# fallback; Z0_PEERS replaces them with fixed peers.
case "$network" in
    main) default_seeds=$(sed -n 's/^Z0D_ARGS=//p' /opt/z0/examples/main.env | head -n 1 | grep -o -- '--seed [^ ]*' | tr '\n' ' ') ;;
    test) default_seeds="--seed seed1.z0.network:19931 --seed seed2.z0.network:19931" ;;
    *) echo "Z0_NETWORK must be main or test" >&2; exit 2 ;;
esac

die() { echo "$*" >&2; exit 1; }

# The genesis is copied once. The suites follow the image, so an upgrade brings the keys of
# the release it runs.
install_bundle() {
    src=/opt/z0/network
    if [ ! -f "$data/genesis.json" ]; then
        [ -f "$src/genesis.json" ] || die "this image has no network bundle: copy genesis.json, payment-suites/ and stake-suites/ into the data volume"
        if [ -f "$src/genesis.json.sha256" ]; then
            (cd "$src" && sha256sum -c --quiet genesis.json.sha256) || die "genesis.json does not match genesis.json.sha256"
        fi
        cp -a "$src/genesis.json" "$data/"
        echo "genesis installed in $data"
    fi
    for d in payment-suites stake-suites epoch-roots; do
        [ -d "$src/$d" ] || continue
        mkdir -p "$data/$d"
        cp -a "$src/$d/." "$data/$d/"
    done
}

passphrase_file() {
    for f in "${Z0_WALLET_PASSPHRASE_FILE:-}" /run/secrets/z0_wallet_passphrase; do
        [ -n "$f" ] && [ -f "$f" ] && { echo "$f"; return 0; }
    done
    return 1
}

role=${1:-node}
[ $# -gt 0 ] && shift

case "$role" in
    node)
        install_bundle
        if [ -n "${Z0_PEERS:-}" ]; then seeds=""; else seeds=$default_seeds; fi
        # shellcheck disable=SC2086
        exec z0d --network "$network" $seeds ${Z0D_ARGS:-} "$data" 0.0.0.0:9930 0.0.0.0:9931 ${Z0_PEERS:-} "$@"
        ;;
    wallet-rpc)
        # The suite package of this release. Before block 40,320 run the previous package
        # with the suite pinned (docs/exchanges.md, Upgrading): Z0_PA2_PACKAGE=pa2-main-d2g
        # and Z0_WALLET_RPC_ARGS="--pa2-suite 3".
        package=${Z0_PA2_PACKAGE:-pa2-$network-d2g8}
        wallet=${Z0_WALLET_FILE:-$data/wallet.json}
        [ -f "$wallet" ] || die "no wallet at $wallet: create one first (see README, Exchange wallet server)"
        pass=$(passphrase_file) || die "no passphrase: mount it as the secret z0_wallet_passphrase or set Z0_WALLET_PASSPHRASE_FILE"
        for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
            [ -f "$node_dir/rpc-token" ] && break
            echo "waiting for the node token in $node_dir"
            sleep 5
        done
        exec z0-wallet-rpc \
            --wallet "$wallet" \
            --passphrase-file "$pass" \
            --listen 0.0.0.0:9940 \
            --token-file "$data/rpc-token" \
            --node "$node_url" \
            --node-token-file "$node_dir/rpc-token" \
            --prover-kind pa2 \
            --pa2-prover /usr/local/bin/pa2-prover \
            --pa2-keys "$node_dir/payment-suites/$package" \
            --pa2-cache "$data/pa2-cache/$package" \
            ${Z0_WALLET_RPC_ARGS:-} \
            "$@"
        ;;
    explorer)
        exec z0-explorer --listen 0.0.0.0:9950 --node "$node_url" --token-file "$node_dir/rpc-token" "$@"
        ;;
    wallet)
        exec z0-wallet "$@"
        ;;
    health)
        case "${1:-node}" in
            node)
                token=$(cat "$data/rpc-token")
                curl -fsS -m 5 -H "Authorization: Bearer $token" -d "{\"method\":\"getinfo\",\"params\":{}}" http://127.0.0.1:9930 >/dev/null
                ;;
            wallet-rpc) curl -sS -m 5 -o /dev/null http://127.0.0.1:9940 ;;
            explorer) curl -fsS -m 5 -o /dev/null http://127.0.0.1:9950/ ;;
        esac
        ;;
    *)
        exec "$role" "$@"
        ;;
esac
