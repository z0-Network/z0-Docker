# z0 Docker

Docker image and Compose setup for a z0 full node, the exchange wallet server and the block
explorer. The image is built from the z0 Linux release archive.

Image: `th0rigin/z0` on Docker Hub. Source of the binaries: https://github.com/z0-Network/z0

## Requirements

| | Node | Node and wallet server |
|---|---|---|
| CPU | 2 cores | 4 cores |
| Memory | 2 GB | 8 GB (one withdrawal proof needs up to 5.4 GB) |
| Disk | 20 GB, SSD | 40 GB, SSD |

Docker Engine 24 or later with Compose v2, on x86_64 Linux.

## Run a node

```
git clone https://github.com/z0-Network/z0-Docker.git
cd z0-Docker
cp .env.example .env
docker compose up -d
```

On the first start the node copies the network bundle (genesis, payment and stake suites) into
its volume and connects to the seed nodes. Open TCP port 9931 in the firewall to accept inbound
peers. The node RPC is published on 127.0.0.1:9930 only.

Check the genesis id against the launch announcement:

```
docker compose logs z0d | grep genesis
```

Status:

```
TOKEN=$(docker compose exec -T z0d cat /data/rpc-token)
curl -s -H "Authorization: Bearer $TOKEN" -d '{"method":"getinfo","params":{}}' http://127.0.0.1:9930
```

The node is healthy once it answers RPC. A new node validates every block from genesis, so the
first sync takes a while.

## Exchange wallet server

1. Store the wallet passphrase in a file only the operator can read:

   ```
   mkdir -m 700 secrets
   (umask 022; openssl rand -hex 32 > secrets/wallet-passphrase)
   ```

2. Create the wallet. The 24 recovery words are printed once: write them down and keep them
   offline.

   ```
   docker compose run --rm wallet-rpc wallet create --network z0-main \
     --wallet /data/wallet.json --passphrase-file /run/secrets/z0_wallet_passphrase \
     --node http://z0d:9930 --token-file /node/rpc-token
   ```

   To restore an existing wallet use `wallet restore` with the same options.

3. Start the wallet server:

   ```
   docker compose --profile exchange up -d
   ```

The server listens on 127.0.0.1:9940. Its bearer token:

```
docker compose exec -T wallet-rpc cat /data/rpc-token
```

Example calls:

```
T=$(docker compose exec -T wallet-rpc cat /data/rpc-token)
curl -s -H "Authorization: Bearer $T" -d '{"method":"new_address","params":{"label":"customer-1"}}' http://127.0.0.1:9940
curl -s -H "Authorization: Bearer $T" -d '{"method":"get_transfers","params":{"out":false}}' http://127.0.0.1:9940
```

- One subaddress per customer. Credit each incoming transfer once, keyed by its `commitment`,
  when `final` is true (about 4 minutes after the block).
- `transfer` returns a job: poll `get_transfer_status`. `Z0_PROVER_MEMORY_GIB` in `.env` limits
  the memory of one proof.
- Cold storage: keep the spending wallet offline and run the server on a watch-only wallet
  (`wallet export-view-key`, then `wallet create-watch`).

The full method reference is in docs/exchanges.md of the z0 repository.

## Block explorer

```
docker compose --profile explorer up -d
```

The explorer is published on 127.0.0.1:9950. Put a reverse proxy with TLS in front of it to
serve it publicly.

## Settings

`.env`:

| Variable | Default | |
|---|---|---|
| `Z0_VERSION` | 3.0.0 | image tag |
| `Z0_NETWORK` | main | `main` or `test` |
| `Z0_P2P_PORT` | 9931 | P2P port on the host |
| `Z0_RPC_PORT` | 9930 | node RPC on 127.0.0.1 |
| `Z0_WALLET_RPC_PORT` | 9940 | wallet server on 127.0.0.1 |
| `Z0_EXPLORER_PORT` | 9950 | explorer on 127.0.0.1 |
| `Z0_PEERS` | seed nodes | peers as `host:port` or `host:port#fingerprint`, space separated |
| `Z0_PROVER_MEMORY_GIB` | 6 | memory of one withdrawal proof |
| `Z0_PA2_PACKAGE` | `pa2-main-d2g8` | key package of the wallet server |
| `Z0_PA2_NEXT_PACKAGE` | `pa2-main-d2w` | key package from block 60,480 |
| `Z0_WALLET_RPC_ARGS` | | extra wallet server flags |

Volumes: `z0_node` (chain, RPC token, P2P identity), `z0_wallet` (wallet file, server token),
`z0_explorer` (explorer history). Back up `z0_wallet`, and keep the recovery words apart from it.

## Docker without Compose

```
docker volume create z0-node
docker run -d --name z0d --restart unless-stopped \
  -p 9931:9931 -p 127.0.0.1:9930:9930 -v z0-node:/data th0rigin/z0:3.0.0
```

The image runs as user 10001. Commands: `node` (default), `wallet-rpc`, `explorer`,
`wallet <args>` for the wallet command line, or any program in the image.

## Upgrade

```
docker compose pull
docker compose up -d
```

The volumes keep the chain and the wallet. At start the node takes the payment, stake and
epoch packages of the image, so the keys always match the release.

3.0.0 is a network upgrade at blocks 60,480 (2 January 2027), 63,360 and 72,000. A node older
than 3.0.0 stops following the chain at block 60,480. The wallet server proves with suite 4 until
that block and with suite 5 from there, with no restart. Remove `Z0_PA2_PACKAGE` and
`--pa2-suite` from `.env` if they are still set from an earlier upgrade.

## Build the image

From a release archive in `dist/`:

```
cp z0-3.0.0-g<commit>-x86_64-linux-gnu.tar.gz dist/
docker build -t th0rigin/z0:3.0.0 .
```

Or downloaded from the release page and checked against its SHA-256 from `SHA256SUMS`:

```
docker build --build-arg Z0_VERSION=3.0.0 --build-arg Z0_COMMIT=<commit> --build-arg Z0_SHA256=<sha256> \
  -t th0rigin/z0:3.0.0 .
```

The build also checks every file of the archive against its own `SHA256SUMS` and runs
`z0d capabilities` in the image.

## License

MIT, see LICENSE. The binaries come with the notices in /opt/z0 of the image.
