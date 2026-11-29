#!/bin/sh
# Starts a Docker daemon inside the container, when the container is allowed to run one.
# Called by the entrypoint; safe to run again by hand.
#
#   DOCKER_DAEMON     auto (default): start when the container is privileged and no socket is mounted
#                     on: start, and fail when the daemon cannot run
#                     off: never start
#   DOCKER_NETWORK    auto (default): isolated when another Docker daemon already owns this network
#                     namespace, which is what the host network looks like; direct otherwise
#                     isolated | direct: force one
#   DOCKER_DATA_ROOT  where images, containers and volumes live; default /cache/docker
#   DOCKERD_ARGS      extra arguments for dockerd
set -e

MODE="${DOCKER_DAEMON:-auto}"
NETWORK="${DOCKER_NETWORK:-auto}"
DATA_ROOT="${DOCKER_DATA_ROOT:-/cache/docker}"
NETNS="dind"
LOG="/var/log/dockerd.log"
NETWORK_LOG="/var/log/dockerd-network.log"

say() {
  echo "docker-daemon: $*" >&2
}

# In auto mode a container that cannot run a daemon simply has none
give_up() {
  if [ "$MODE" = "on" ]; then
    say "$*"
    exit 1
  fi

  exit 0
}

case "$MODE" in
  off) exit 0 ;;
  auto | on) ;;
  *)
    say "DOCKER_DAEMON must be auto, on or off"
    exit 1
    ;;
esac

case "$NETWORK" in
  auto | isolated | direct) ;;
  *)
    say "DOCKER_NETWORK must be auto, isolated or direct"
    exit 1
    ;;
esac

# A socket mounted from outside already is a Docker
if mountpoint -q /var/run/docker.sock 2>/dev/null; then
  exit 0
fi

if pgrep -x dockerd > /dev/null 2>&1; then
  exit 0
fi

command -v dockerd > /dev/null 2>&1 || give_up "dockerd is not installed"

# Only a privileged container may create namespaces and mounts
unshare --mount true 2>/dev/null || give_up "the container is not privileged"

# The container's own filesystem keeps these over a restart, and a stale PID stops the daemon
rm -f /var/run/docker.sock /var/run/docker.pid /var/run/docker/containerd/containerd.pid

# cgroup v2: a cgroup that holds processes cannot hand its controllers to child cgroups, so
# every process moves one level down first. This is what Docker's own dind image does
if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
  mkdir -p /sys/fs/cgroup/init

  attempt=0

  while [ "$attempt" -lt 5 ]; do
    xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs 2>/dev/null || :

    if sed -e 's/ / +/g' -e 's/^/+/' < /sys/fs/cgroup/cgroup.controllers \
      > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null; then
      break
    fi

    attempt=$((attempt + 1))
  done
fi

if [ "$NETWORK" = "auto" ]; then
  if [ -e /sys/class/net/docker0 ]; then
    NETWORK="isolated"
  else
    NETWORK="direct"
  fi
fi

mkdir -p "$DATA_ROOT"

if [ "$NETWORK" = "isolated" ]; then
  # The container shares its network namespace with another Docker daemon, the host's. A second
  # daemon here would fight it for docker0 and for the firewall rules, so this one gets a network
  # namespace of its own. pasta connects that namespace to the outside in user space: the host's
  # interfaces and firewall are not touched.
  host_netns="$(readlink /proc/self/ns/net)"

  ip netns delete "$NETNS" 2>/dev/null || :
  rm -f "/run/netns/$NETNS"
  ip netns add "$NETNS"
  ip -n "$NETNS" link set lo up

  # Ports bound in the namespace are forwarded from the outside as they appear: a port published
  # on 127.0.0.1 is reachable from this container only, a port published on every address is
  # reachable wherever the host is. Nothing of the host is forwarded into the namespace.
  pasta --runas 0:0 --netns "$NETNS" --config-net --no-map-gw --ns-ifname eth0 \
    --tcp-ports auto --udp-ports auto --tcp-ns none --udp-ns none --host-lo-to-ns-lo \
    --log-file "$NETWORK_LOG" > /dev/null 2>&1 \
    || give_up "pasta could not connect the network namespace, see $NETWORK_LOG"

  # The daemon also gets its own view of /sys, which describes the network namespace of whoever
  # mounted it. The first argument guards against ever starting in the host's namespace.
  # shellcheck disable=SC2016,SC2086
  setsid -f nsenter --net="/run/netns/$NETNS" unshare --mount --propagation slave sh -c '
    [ "$(readlink /proc/self/ns/net)" != "$1" ] || exit 1
    shift
    mount -t sysfs sysfs /sys && mount -t cgroup2 cgroup2 /sys/fs/cgroup || exit 1
    exec dockerd "$@"
  ' sh "$host_netns" --data-root "$DATA_ROOT" $DOCKERD_ARGS > "$LOG" 2>&1 < /dev/null
else
  # shellcheck disable=SC2086
  setsid -f dockerd --data-root "$DATA_ROOT" $DOCKERD_ARGS > "$LOG" 2>&1 < /dev/null
fi

# Only an explicit "on" waits: the container's start is not held up otherwise
if [ "$MODE" = "on" ]; then
  attempt=0

  while [ "$attempt" -lt 30 ]; do
    if docker info > /dev/null 2>&1; then
      exit 0
    fi

    attempt=$((attempt + 1))
    sleep 1
  done

  say "dockerd did not come up, see $LOG"
  exit 1
fi
