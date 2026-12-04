FROM debian:13

RUN echo "deb http://deb.debian.org/debian trixie-backports main" > /etc/apt/sources.list.d/backports.list
RUN apt update
RUN apt install -y docker-cli openssh-client findutils yq-go/trixie-backports \
  && ln -s /usr/bin/yq-go /usr/local/bin/yq

COPY scripts/*.sh /

WORKDIR /github/workspace

ENTRYPOINT [ "/docker-entrypoint.sh" ]
