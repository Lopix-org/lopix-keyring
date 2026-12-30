# Test-only helper copy. Exceed the PAM wrapper deadline before forking.
/^fn main() -> i64 {/a\
    let marker = d.openat(-100,"/run/lopix-trial/delayed",0xa00c1,0x180)\
    if marker>=0 { os_close(marker as i64) }\
    os_sleep_ms(15000)
