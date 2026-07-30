# zmux

tmux-style terminal sessions that live in **your own AWS account**.

Every `zmux new -s NAME` spins up a fresh EC2 sandbox, installs tmux on it, and
drops you into a tmux session over SSH. Detach with the normal tmux binding
(`Ctrl-b d`), close your laptop, switch networks — the session keeps running in
the cloud. `zmux attach -t NAME` picks it right back up, with full scrollback,
windows, and panes, because it *is* tmux on the remote box.

```
laptop ── ssh ──> EC2 sandbox (your AWS) ── tmux session "NAME" (persistent)
```

## Requirements

- AWS CLI v2 with credentials configured (`aws configure`)
- `ssh` (present on macOS/Linux by default)
- Python 3.8+ (uses only the standard library — no pip installs)
- IAM permissions from [`iam-policy.json`](iam-policy.json) — attach with:

  ```sh
  aws iam put-user-policy --user-name <YOUR_USER> --policy-name zmux \
      --policy-document file://iam-policy.json
  ```

Check everything at once:

```sh
zmux doctor
```

## Install

```sh
./install.sh          # symlinks zmux into /usr/local/bin (or ~/.local/bin)
```

## Usage

```sh
zmux new -s dev                    # launch a sandbox, attach to tmux session "dev"
# ... work ... then Ctrl-b d to detach; the session keeps running in AWS

zmux ls                            # list all sessions/sandboxes
zmux attach -t dev                 # reattach (alias: zmux a -t dev)
zmux new -A -s dev                 # attach-or-create, like tmux new -A

zmux run -t dev -- htop --version  # one-off command on the sandbox
zmux send-keys -t dev 'make test' Enter   # type into the live tmux window
zmux ssh -t dev                    # raw shell outside tmux
zmux ip -t dev                     # sandbox public IP

zmux stop -t dev                   # stop the instance (disk persists, ~$0 compute)
zmux attach -t dev                 # auto-starts a stopped sandbox and reattaches

zmux kill-session -t dev           # terminate the sandbox
zmux kill-server                   # terminate ALL zmux sandboxes in the region
```

Options on `new`:

| flag | meaning |
|---|---|
| `-s NAME` | session name (required) |
| `-A` | attach if it already exists |
| `-d` | create detached (don't attach) |
| `--type t3.micro` | EC2 instance type (Graviton like `t4g.small` works too) |
| `--disk 30` | root volume GB |
| `--region us-west-2` | any command accepts `--region`; default comes from AWS config, `ZMUX_REGION`, else `us-east-1` |

## How it works

- **One sandbox per session.** Each session is its own EC2 instance (default
  `t3.micro`, latest Amazon Linux 2023), tagged `zmux:session=<name>` — the
  tags are the source of truth, so `zmux ls` works from any machine with the key.
- **Persistence = tmux on the remote box.** Attach is
  `ssh -t <sandbox> tmux new-session -A -s <name>`. Your connection can die;
  the session can't (until you kill or stop the instance).
- **First run bootstraps infra automatically:** an ed25519 key pair
  (`~/.zmux/keys/`, mode 0600) and a `zmux` security group that allows SSH
  **only from your current public IP**. Every attach re-checks your IP and
  authorizes it if it changed.
- Local state (session → instance/region) is cached in `~/.zmux/state.json`.

## Cost

Sandboxes run until you `stop` or `kill` them. A `t3.micro` is ~$0.01/hour
(~$7.50/month if left running 24/7) plus a few cents/month for the EBS volume.
`zmux ls` is the habit that keeps the bill boring; `zmux kill-server` nukes
everything.

## Security notes

- SSH is restricted to your public IP (`/32`), not the whole internet.
- The private key never leaves `~/.zmux/keys/` on your machine.
- Sandboxes get no IAM role — they can't touch the rest of your AWS account.
