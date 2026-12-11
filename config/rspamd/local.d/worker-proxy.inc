# /etc/rspamd/local.d/worker-proxy.inc — ASMR: Rspamd as a Postfix milter, only on 127.0.0.1
milter = yes;
timeout = 120s;
bind_socket = "127.0.0.1:11332";
upstream "local" {
  default = yes;
  self_scan = yes;
}
