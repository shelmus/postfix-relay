#!/bin/sh
set -e

RELAY_HOST="${RELAY_HOST:?RELAY_HOST must be set}"
RELAY_PORT="${RELAY_PORT:-25}"
MAIL_DOMAIN="${MAIL_DOMAIN:-relay.local}"
MY_NETWORKS="${MY_NETWORKS:-0.0.0.0/0}"
CREDENTIALS_FILE="/etc/postfix/credentials/users"
TLS_CERT="/etc/postfix/tls/tls.crt"
TLS_KEY="/etc/postfix/tls/tls.key"

# --- Verify TLS certificate ---
if [ ! -f "$TLS_CERT" ] || [ ! -f "$TLS_KEY" ]; then
  echo "ERROR: TLS certificate not found at $TLS_CERT / $TLS_KEY"
  exit 1
fi

# --- SASL config (must be written before saslpasswd2 is called) ---
mkdir -p /etc/sasl2
cat > /etc/sasl2/smtpd.conf <<EOF
pwcheck_method: auxprop
auxprop_plugin: sasldb
mech_list: SCRAM-SHA-256 SCRAM-SHA-1 PLAIN LOGIN
EOF

# --- Load SASL credentials ---
if [ -f "$CREDENTIALS_FILE" ]; then
  while IFS=: read -r username password rest; do
    [ -z "$username" ] && continue
    [ -z "$password" ] && continue
    echo "Loading SASL user: $username"
    if ! echo "$password" | saslpasswd2 -p -c -u "$MAIL_DOMAIN" "$username"; then
      echo "ERROR: saslpasswd2 failed for user '$username'"
      exit 1
    fi
  done < "$CREDENTIALS_FILE"
  # Make sasldb readable by Postfix
  if [ -f /etc/sasldb2 ]; then
    chown postfix:postfix /etc/sasldb2
    chmod 640 /etc/sasldb2
  else
    echo "WARNING: sasldb2 was not created — check credentials file format (expected username:password per line)"
  fi
else
  echo "WARNING: No credentials file found at $CREDENTIALS_FILE"
fi

# --- Postfix main.cf ---
cat > /etc/postfix/main.cf <<EOF
myhostname = $MAIL_DOMAIN
mydomain = $MAIL_DOMAIN
myorigin = \$mydomain
mydestination =
relayhost = [$RELAY_HOST]:$RELAY_PORT

inet_interfaces = all
inet_protocols = ipv4

mynetworks = $MY_NETWORKS

smtpd_sasl_auth_enable = yes
smtpd_sasl_local_domain = \$myhostname
smtpd_sasl_security_options = noanonymous
smtpd_recipient_restrictions = permit_sasl_authenticated, reject

smtpd_tls_cert_file = $TLS_CERT
smtpd_tls_key_file = $TLS_KEY
smtpd_tls_security_level = may
smtpd_tls_loglevel = 1

maillog_file = /dev/stdout
EOF

# --- Postfix master.cf: enable submission on 587 with SASL ---
cat > /etc/postfix/master.cf <<EOF
smtp      inet  n       -       n       -       -       smtpd
submission inet  n       -       n       -       -       smtpd
  -o syslog_name=postfix/submission
  -o smtpd_tls_security_level=encrypt
  -o smtpd_sasl_auth_enable=yes
  -o smtpd_recipient_restrictions=permit_sasl_authenticated,reject
  -o smtpd_relay_restrictions=permit_sasl_authenticated,reject
pickup    unix  n       -       n       60      1       pickup
cleanup   unix  n       -       n       -       0       cleanup
qmgr      unix  n       -       n       300     1       qmgr
tlsmgr    unix  -       -       n       1000?   1       tlsmgr
rewrite   unix  -       -       n       -       -       trivial-rewrite
bounce    unix  -       -       n       -       0       bounce
defer     unix  -       -       n       -       0       bounce
trace     unix  -       -       n       -       0       bounce
verify    unix  -       -       n       -       1       verify
flush     unix  n       -       n       1000?   0       flush
proxymap  unix  -       -       n       -       -       proxymap
proxywrite unix -       -       n       -       1       proxymap
smtp      unix  -       -       n       -       -       smtp
relay     unix  -       -       n       -       -       smtp
        -o syslog_name=postfix/\$service_name
showq     unix  n       -       n       -       -       showq
error     unix  -       -       n       -       -       error
retry     unix  -       -       n       -       -       error
discard   unix  -       -       n       -       -       discard
local     unix  -       n       n       -       -       local
virtual   unix  -       n       n       -       -       virtual
lmtp      unix  -       -       n       -       -       lmtp
anvil     unix  -       -       n       -       1       anvil
scache    unix  -       -       n       -       1       scache
postlog   unix-dgram n  -       n       -       1       postlogd
EOF

# --- Start Postfix in foreground ---
exec postfix start-fg
