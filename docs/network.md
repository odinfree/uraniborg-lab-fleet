# Network

The goal fits in one sentence. The machines that need each other reach each other on a private network, no service of the lab listens on a public address, and the laptop can join from anywhere.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

## Two networks, two jobs

- **The lab's wired network** carries the heavy traffic, such as model weights, results and backups. The NAS belongs on this network only.
- **The overlay network** connects the laptop and the lab machines wherever they are. It carries the control traffic, which is the scheduler, SSH and the agent terminals.

Steering needs no weights, so the NAS can stay off the overlay.

## Choose an overlay

Any overlay network that gives each machine a stable private address will do. There are two families.

- **WireGuard that you run yourself.** It needs no account and no third party. It does need one machine with a reachable address to act as the hub. The next section sets it up.
- **A mesh VPN that sets up the connections for you.** Several products and open-source projects do this. They get through most networks without a hub of your own. In exchange, an account or a coordination server becomes part of your security.

## WireGuard with a hub

A network without a public address cannot accept connections. So one machine with a reachable address becomes the hub, and every other machine dials out to it. No other machine has to accept a connection from outside.

The hub can be a small server you rent. It can also be a lab machine, if it has a reachable address.

1. Install WireGuard on every machine. See the [install page](https://www.wireguard.com/install/).
2. Create a key pair on every machine, in a new folder outside any repository. The private key never leaves the machine. `umask 077` makes the key file readable by you only.

   ```bash
   umask 077
   wg genkey | tee privatekey | wg pubkey > publickey
   ```

   Once the machine's config file holds the private key, delete the `privatekey` file.

3. On the hub, fill in [`wg-hub.conf`](../examples/network/wg-hub.conf) with one `[Peer]` block per machine and save it as `/etc/wireguard/wg0.conf`, owned by root, with mode 600.
4. Still on the hub, let the machines reach each other through it. First set the hub's firewall to refuse forwarding by default, and to allow it only from the WireGuard interface to the WireGuard interface. The hub should pass overlay traffic. It should not become a way from the overlay into its own network. Then turn on packet forwarding. That setting covers the whole machine, so look at its other interfaces first. Add it to a file in `/etc/sysctl.d/` to keep it after a restart.

   ```bash
   sudo sysctl -w net.ipv4.ip_forward=1
   ```
5. On every other machine, fill in [`wg-node.conf`](../examples/network/wg-node.conf) and save it the same way.
6. Start the interface now and at every boot. On Linux with systemd, run this.

   ```bash
   sudo systemctl enable --now wg-quick@wg0
   ```

   On macOS, use the WireGuard app or the command line tools from a package manager with the same file.
7. Check that the machines answer on each other's overlay addresses.

   ```bash
   sudo wg show
   ping <SERVER_OVERLAY_ADDR>
   ```

The [WireGuard quick start](https://www.wireguard.com/quickstart/) covers the details. These two files are templates. They were not run as part of this repository's checks.

Machines that share the lab's wired network can also list each other as peers, with their wired addresses as endpoints. Their traffic then stays on the wire, and the hub only carries the laptop. The node template ends with a block for that.

These are easy to miss. They were not tested for this guide.

- `PersistentKeepalive` keeps the path to a machine behind NAT open. Without it the hub cannot reach that machine until the machine sends something.
- `AllowedIPs` is a filter and a routing table at once. Two peers must not claim the same address.
- When the hub is down, machines that know each other only through the hub lose each other.

The hub forwards traffic between the machines, so it can read anything that is not encrypted a second time. That is one reason to turn on TLS in the scheduler as well.

## Rules this guide sets for every machine

- Services listen on the overlay address or on the loopback address. Nothing listens on every interface.
- The firewall refuses everything from outside by default. Open only what a service needs, and only on the overlay or the lab's wired network.
- SSH accepts keys only, and only from the overlay or the lab's wired network.
- No port is forwarded to a lab machine from outside. The one exception is the WireGuard port, when a lab machine is the hub.

## The laptop is the control point

The laptop holds the overlay key, an SSH key and a scheduler token. Protect it accordingly.

- Encrypt its disk and lock its screen.
- Protect the SSH key with a passphrase or a hardware key.
- Use a lane token for daily work ([Scheduler](scheduler.md)). Keep the management token somewhere you have to fetch it from.
- Write down what to do when the laptop is lost, before you need it. [Operations](operations.md) has the list.
