# Claude Code with the same tools as on the Mac. System packages live in the
# image; Claude Code and the language toolchains (Rust, Go, Foundry, uv,
# Tectonic) are installed at the first start into the persistent home, where
# they update themselves, like on the Mac.
FROM node:24-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      autoconf automake bash bat build-essential ca-certificates cmake curl fd-find file fzf gh git \
      imagemagick iperf3 jq less libssl-dev lua5.4 neovim nmap openjdk-17-jdk-headless openssh-client \
      pkg-config procps python3 python3-numpy python3-pip python3-venv ripgrep sqlite3 tree unzip wget \
      uuid-runtime xz-utils zip \
 && ln -s /usr/bin/fdfind /usr/local/bin/fd && ln -s /usr/bin/batcat /usr/local/bin/bat \
 && rm -rf /var/lib/apt/lists/*
# Everything installed in the home is on the PATH, for docker exec too
ENV PATH=/home/claude/.local/bin:/home/claude/.cargo/bin:/home/claude/.local/go/bin:/home/claude/go/bin:/home/claude/.foundry/bin:$PATH
COPY entrypoint.sh claude-journal claude-usage task-runner mem-guard /usr/local/bin/
COPY CLAUDE.md calculs.md recherche.md task-settings.json /usr/local/share/claude/
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
# No session pre-created at start: each restart would add an empty
# conversation in the apps; conversations start from the app only
CMD ["claude", "remote-control", "--name", "NAS", "--no-create-session-in-dir"]
