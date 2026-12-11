# /etc/rspamd/local.d/logging.inc — ASMR: one line per message, WITHOUT subject or recipients (privacy).
# asmrd-ctl reads this log for the status, the daily summary and the watchdog.
type = "file";
filename = "/var/log/rspamd/rspamd.log";
level = "notice";
log_format = "id: <$mid>,$if_qid{ qid: <$>,}$if_ip{ ip: $,}$if_user{ user: $,}$if_smtp_from{ from: <$>,} (default: $is_spam ($action): [$scores] [$symbols]), len: $len, time: $time_real";
