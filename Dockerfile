FROM alpine:latest

RUN apk --no-cache add \
    bash \
    tar \
    xz \
    grep \
    coreutils

COPY backup.sh /root/bin/backup.sh

RUN chmod 755 /root/bin/backup.sh

VOLUME /backup

ENTRYPOINT ["/root/bin/backup.sh"]
CMD ["backup"]
