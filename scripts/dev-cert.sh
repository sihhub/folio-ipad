#!/bin/sh
# 같은 와이파이(또는 같은 Tailscale tailnet)의 iPad에서 HTTPS로 열기 위한 개발용 인증서를 만든다.
# 서비스 워커와 공유 시트는 보안 컨텍스트(HTTPS)에서만 동작하기 때문이다.
#
# - 로컬 인증 기관(CA)은 저장소 밖에 한 번만 만든다. iPad에 설치하는 것은 이 CA의 공개 인증서뿐이다.
#   CA에는 이름 제약을 걸어 .local · localhost · 사설 IP · Tailscale IP(100.64.0.0/10) 말고는
#   서명해도 신뢰되지 않게 한다.
# - 서버 인증서(.cert/dev.pem)는 지금 Mac 이름·사설 IP·Tailscale IP로 만든다. IP가 바뀌면 다시 실행한다.
set -eu

cd "$(dirname "$0")/.."
CA_DIR="${SKETCH_GUIDE_CA_DIR:-$HOME/Library/Application Support/sketch-guide/dev-ca}"
OUT=.cert
HOST="$(scutil --get LocalHostName).local"

mkdir -p "$CA_DIR" "$OUT"
chmod 700 "$CA_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [ ! -f "$CA_DIR/ca.pem" ]; then
  cat > "$TMP/ca.cnf" <<'CNF'
[req]
distinguished_name = dn
[dn]
[v3_ca]
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
nameConstraints = critical, permitted;DNS:local, permitted;DNS:localhost, permitted;IP:127.0.0.0/255.0.0.0, permitted;IP:10.0.0.0/255.0.0.0, permitted;IP:172.16.0.0/255.240.0.0, permitted;IP:192.168.0.0/255.255.0.0, permitted;IP:100.64.0.0/255.192.0.0
CNF
  openssl req -x509 -new -nodes -newkey rsa:2048 -sha256 -days 3650 \
    -subj "/CN=sketch-guide dev CA" \
    -keyout "$CA_DIR/ca-key.pem" -out "$CA_DIR/ca.pem" \
    -config "$TMP/ca.cnf" -extensions v3_ca 2>/dev/null
  chmod 600 "$CA_DIR/ca-key.pem"
  echo "새 CA를 만들었다: $CA_DIR"
fi

SAN="DNS:$HOST, DNS:localhost, IP:127.0.0.1"
for ip in $(ifconfig | awk '/inet /{print $2}'); do
  case "$ip" in
    10.* | 192.168.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | \
      100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*) SAN="$SAN, IP:$ip" ;;
  esac
done

cat > "$TMP/leaf.cnf" <<CNF
[v3_leaf]
basicConstraints = CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = $SAN
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid, issuer
CNF
openssl req -new -nodes -newkey rsa:2048 -subj "/CN=$HOST" \
  -keyout "$OUT/dev-key.pem" -out "$TMP/dev.csr" 2>/dev/null
# iOS는 사용자가 설치한 CA로 서명한 서버 인증서도 유효 기간이 825일을 넘으면 거부한다.
openssl x509 -req -sha256 -days 825 -in "$TMP/dev.csr" \
  -CA "$CA_DIR/ca.pem" -CAkey "$CA_DIR/ca-key.pem" -set_serial "0x$(openssl rand -hex 16)" \
  -extfile "$TMP/leaf.cnf" -extensions v3_leaf -out "$OUT/dev.pem" 2>/dev/null
chmod 600 "$OUT/dev-key.pem"
cp "$CA_DIR/ca.pem" "$OUT/sketch-guide-dev-ca.pem"

echo "서버 인증서: $OUT/dev.pem ($SAN)"
echo "iPad에 보낼 CA 인증서: $OUT/sketch-guide-dev-ca.pem"
