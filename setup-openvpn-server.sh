#!/bin/bash
# OpenVPN auto-install script for CentOS Stream 10
# Tested on CentOS Stream 10 (Coughlan)

set -e

# 1. Install dependencies
dnf install -y epel-release
dnf install -y openvpn easy-rsa firewalld

# 2. Create Easy-RSA directory
mkdir -p /etc/openvpn/easy-rsa
cp -r /usr/share/easy-rsa/3/* /etc/openvpn/easy-rsa/
cd /etc/openvpn/easy-rsa

# 3. Initialize PKI & build CA
./easyrsa init-pki
echo -ne "\n" | ./easyrsa build-ca nopass

# 4. Generate server certificate
./easyrsa gen-req server nopass
./easyrsa sign-req server server <<< "yes"

# 5. Generate Diffie-Hellman & TLS key
./easyrsa gen-dh
openvpn --genkey --secret ta.key

# 6. Generate client certificate
./easyrsa gen-req client1 nopass
./easyrsa sign-req client client1 <<< "yes"

# 7. Copy certificates to OpenVPN directory
mkdir -p /etc/openvpn/server
cp pki/ca.crt pki/issued/server.crt pki/private/server.key pki/dh.pem ta.key /etc/openvpn/server/
cp pki/issued/client1.crt pki/private/client1.key /etc/openvpn/server/
cp pki/ca.crt /etc/openvpn/server/

# 8. Create server.conf
cat > /etc/openvpn/server/server.conf <<EOF
port 1194
proto udp
dev tun
ca /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key /etc/openvpn/server/server.key
dh /etc/openvpn/server/dh.pem
tls-auth /etc/openvpn/server/ta.key 0
cipher AES-256-CBC
auth SHA256
server 10.8.0.0 255.255.255.0
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 8.8.8.8"
push "dhcp-option DNS 8.8.4.4"
keepalive 10 120
persist-key
persist-tun
status /var/log/openvpn-status.log
verb 3
EOF

# 9. Start and enable OpenVPN service
systemctl enable openvpn-server@server --now

# 10. Configure firewall & IP forwarding
firewall-cmd --add-service=openvpn --permanent
firewall-cmd --add-masquerade --permanent
firewall-cmd --zone=public --add-port=1194/udp --permanent
firewall-cmd --permanent --direct --add-rule ipv4 nat POSTROUTING 0 -s 10.8.0.0/24 -o $(ip route | grep '^default' | awk '{print $5}') -j MASQUERADE
firewall-cmd --reload

echo "net.ipv4.ip_forward = 1" >> /etc/sysctl.conf
sysctl -p

# 11. Generate client configuration
cat > /etc/openvpn/server/client1.ovpn <<EOF
client
dev tun
proto udp
remote $(hostname -I | awk '{print $1}') 1194
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
tls-auth ta.key 1
cipher AES-256-CBC
auth SHA256
verb 3

<ca>
$(cat /etc/openvpn/server/ca.crt)
</ca>
<cert>
$(cat /etc/openvpn/server/client1.crt)
</cert>
<key>
$(cat /etc/openvpn/server/client1.key)
</key>
<tls-auth>
$(cat /etc/openvpn/server/ta.key)
</tls-auth>
EOF

echo "✅ OpenVPN has been installed and started"
echo "Client configuration file: /etc/openvpn/server/client1.ovpn"
