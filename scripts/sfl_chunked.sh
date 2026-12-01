#!/bin/bash
# Chunked SFL upload driven by litex_term.
#
# The CH347 link stops accepting bytes about 1.2 MB into a transfer and the device
# then reports a frame timeout, so large images are sent one chunk per serial boot
# session. litex_term is the proven SFL client here; it is patched to skip the
# final jump (LITEX_TERM_NO_JUMP) and is interrupted after each chunk so that it
# aborts the session and the device returns to its console for the next one.
#
#   ./sfl_chunked.sh <file> <base-addr> [chunk-bytes] [pty]
set -u
FILE=$1
BASE=$2
CHUNK=${3:-1048576}
PTY=${4:-$(head -1 /tmp/pty.log)}

cd ~/workspace/p2611002/build/linux
. ~/workspace/p2611002/.venv/bin/activate

SIZE=$(stat -c%s "$FILE")
N=$(( (SIZE + CHUNK - 1) / CHUNK ))
echo "== $FILE: $SIZE bytes -> $BASE in $N chunk(s) of $CHUNK, pty $PTY"

rm -f /tmp/sflchunk_*
split -b "$CHUNK" -d -a 3 "$FILE" /tmp/sflchunk_

i=0
off=0
for f in /tmp/sflchunk_*; do
    addr=$(printf "0x%08X" $((BASE + off)))
    name=$(basename "$f")
    cp "$f" "./$name"
    cat > /tmp/sflchunk.json <<EOF
{
    "$name":    "$addr",
    "bootargs": {"addr": "0x40000000"}
}
EOF
    log=/tmp/sfl_$i.log
    # Make sure the device is sitting at its console before asking for a transfer:
    # a command sent while it is still booting is simply lost.
    : > /tmp/sfl_tee.bin
    printf '\r' > "$PTY"
    for _ in $(seq 1 40); do
        grep -qa "litex" /tmp/sfl_tee.bin 2>/dev/null && grep -qa "> " /tmp/sfl_tee.bin && break
        sleep 1
    done
    sleep 1
    printf 'serialboot\r' > "$PTY"
    LITEX_TERM_NO_JUMP=1 setsid script -qec "litex_term --safe --serial-boot --images /tmp/sflchunk.json $PTY" /dev/null > "$log" 2>&1 < /dev/null &
    ok=0
    for _ in $(seq 1 240); do
        if grep -q "Upload complete" "$log" 2>/dev/null; then ok=1; break; fi
        if grep -q "Serial boot failed" "$log" 2>/dev/null; then break; fi
        sleep 1
    done
    pkill -INT -f "litex_term --safe --serial-boot --images /tmp/sflchunk.json" 2>/dev/null
    sleep 2
    pkill -f "litex_term --safe --serial-boot --images /tmp/sflchunk.json" 2>/dev/null
    if [ "$ok" != "1" ]; then
        echo "!! chunk $i ($name -> $addr) failed"
        tail -c 300 "$log"
        exit 1
    fi
    rate=$(grep -o "Upload complete ([0-9.]*KB/s)" "$log" | tail -1)
    echo "   chunk $i ok: $name -> $addr  $rate"
    off=$((off + CHUNK))
    i=$((i + 1))
done
echo "== done: $i chunk(s)"
