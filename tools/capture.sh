#!/bin/bash
# 等 adb 接通就立刻抓日志，一直抓到连接自己断开为止。
# 设备在 recovery 里待的时间不长（过一会会黑屏进 fastboot），
# 所以一接通就先把 dmesg 整份存下来，之后再增量抓。
set -u

OUT="${1:-/home/setsuneko/Github/skyward-recovery/work/adb-capture.log}"
SEEN="${OUT}.seen"
: > "$OUT"
: > "$SEEN"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT"; }

serial() {
    adb devices 2>/dev/null | awk 'NR>1 && $2=="recovery" {print $1; exit}'
}

log "等待 adb（recovery 模式）…"

round=0
while true; do
    round=$((round+1))
    s="$(serial)"
    if [ -z "$s" ]; then
        sleep 0.3
        continue
    fi

    log "接通了：$s（第 $round 次）"

    # 一接通先整份 dmesg，这是最要紧的一份，设备可能马上断。
    timeout 25 adb -s "$s" exec-out dmesg > "$OUT.dmesg.$round" 2>/dev/null
    if [ -s "$OUT.dmesg.$round" ]; then
        log "dmesg 已存：$(wc -l < "$OUT.dmesg.$round") 行 -> $OUT.dmesg.$round"

        # 把 skyward 那几行单独摘出来，方便直接看
        grep -i skyward "$OUT.dmesg.$round" | while IFS= read -r line; do
            if ! grep -qxF -- "$line" "$SEEN"; then
                echo "$line" >> "$SEEN"
                echo "$line" | tee -a "$OUT"
            fi
        done
        log "skyward 新增 $(grep -c -i skyward "$OUT.dmesg.$round") 行"

        # 额外状态：binder 节点、keymint 进程、解密相关
        {
            echo "--- binder 节点 ---"
            adb -s "$s" shell "ls -la /dev/binder /dev/hwbinder /dev/vndbinder 2>&1; ls -la /dev/binderfs 2>&1"
            echo "--- 服务进程 ---"
            adb -s "$s" shell "ps -A 2>/dev/null | grep -iE 'keymint|qseecom|hwservicemanager|servicemanager|boot@'"
            echo "--- 分区挂载 ---"
            adb -s "$s" shell "mount | grep -E 'firmware|persist|md1img'"
            echo "--- /firmware ---"
            adb -s "$s" shell "ls /firmware 2>&1 | head -5"
        } >> "$OUT" 2>&1
        log "状态已存"

        # 之后增量跟 dmesg，直到连接断开
        last=0
        while true; do
            sleep 1
            if ! adb -s "$s" shell true >/dev/null 2>&1; then
                log "连接断开了（$s），继续等下一次"
                break
            fi
            timeout 10 adb -s "$s" shell "dmesg | tail -c 20000" > "$OUT.tail.$round" 2>/dev/null || break
            n=$(wc -l < "$OUT.tail.$round" 2>/dev/null || echo 0)
            if [ "$n" -gt "$last" ]; then
                grep -i skyward "$OUT.tail.$round" 2>/dev/null | while IFS= read -r line; do
                    if ! grep -qxF -- "$line" "$SEEN"; then
                        echo "$line" >> "$SEEN"
                        echo "$line" | tee -a "$OUT"
                    fi
                done
                last=$n
            fi
        done
    else
        log "dmesg 抓不到，等一下再试"
        sleep 0.5
    fi
done
