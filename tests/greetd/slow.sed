# Apply to a disposable COPY of receiver.fsc for the deadline test only.
# Mark the instant after authenticated acceptance, before publication.
/^    \/\/ Recheck after/i\
    let marker = d.openat(-100,"/run/lopix-trial/user/validated",0xa00c1,0x180)\
    if marker>=0 { os_close(marker as i64) }\
    os_sleep_ms(225)
