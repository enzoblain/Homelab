# Claude Code with the tools its skills and hooks use. Claude Code itself is
# installed at the first start into the persistent home, where it updates itself.
FROM node:24-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash ca-certificates curl git gh jq less openssh-client procps python3 python3-venv ripgrep unzip \
 && rm -rf /var/lib/apt/lists/*
# Claude Code is installed in the home: on the PATH for docker exec too
ENV PATH=/home/claude/.local/bin:$PATH
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["claude", "remote-control", "--name", "NAS"]
