FROM alpine:3.21

RUN apk add --no-cache \
    postfix \
    cyrus-sasl \
    cyrus-sasl-scram \
    cyrus-sasl-plain \
    cyrus-sasl-login

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 587

ENTRYPOINT ["/entrypoint.sh"]
