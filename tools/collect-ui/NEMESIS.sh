#!/system/bin/sh
# ccNC 테마 준비용: 순정 화면 자료 모으기. 주차(P) 상태에서만 쓰세요.
# 차에서는 읽기만 하고, 쓰는 곳은 이 USB의 K7-CCNC/<날짜-시각>/ 뿐이다.
#   apk/     순정 앱과 프레임워크의 APK (그림, 색, 배치가 들어 있다)
#   code/    홈 화면과 상태 표시줄의 odex (어떤 화면을 어떻게 띄우는지)
#   shots/   복사가 끝난 뒤 일정 간격으로 찍는 화면. 원하는 메뉴를 차례로 열면 된다
#   info/    화면 크기와 밀도, 빌드, 앱과 글꼴 목록
# /data(전화번호부, 최근 목적지 등)와 지도는 읽지 않는다. 다만 shots/에는 화면에 보이는 것이 그대로 찍힌다.
# 순정 저작물이 들어 있으니 결과 폴더를 공개된 곳에 올리지 마세요.
export PATH=/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin:$PATH
export LD_LIBRARY_PATH=/vendor/lib:/system/lib
umask 077
R=${R:-}                          # 시험할 때만 쓰는 가짜 루트
SHOTS=${SHOTS:-30}                # 화면 장수
GAP=${GAP:-6}                     # 화면 사이 간격(초)
MAXFILE=${MAXFILE:-209715200}     # 이보다 큰 파일은 목록에만 남긴다

say() { print -r -- "$*" >> "$OUT/log.txt"; }
toast() {
    am broadcast -a com.hkmc.intent.action.TOAST -e com.hkmc.intent.extra.TOAST_MESSAGE "$1" \
        --ez com.hkmc.intent.extra.TOAST_POPUPSHOWING true >/dev/null 2>&1
}

# 두 번째 단계: 뒤에서 화면을 찍는다
if [ "$1" = shots ]; then
    OUT=$2
    n=0; ok=0
    while [ "$n" -lt "$SHOTS" ]; do
        n=$((n + 1))
        sleep "$GAP"
        [ -d "$OUT/shots" ] || exit 1    # USB를 뽑았다
        f=$OUT/shots/$n.png
        if screencap -p "$f" 2>/dev/null && [ -s "$f" ]; then
            ok=$((ok + 1))
            # 어느 앱의 화면인지: 창 이름만 적는다
            w=$(dumpsys window windows 2>/dev/null | while read -r l; do
                case "$l" in mCurrentFocus=*) print -r -- "$l"; break ;; esac
            done)
            print -r -- "$n $w" >> "$OUT/shots/windows.txt"
        else
            rm -f "$f"
        fi
        [ $((n % 10)) -eq 0 ] && toast "화면 $n / $SHOTS"
    done
    say "화면 $ok / $SHOTS 장"
    sync
    if [ "$ok" -gt 0 ]; then toast "끝났습니다. USB를 빼도 됩니다"
    else toast "화면은 찍지 못했습니다. 나머지 자료는 USB에 있습니다"; fi
    exit 0
fi

USB=$PWD
STAMP=$(date +%Y%m%d-%H%M%S 2>/dev/null)
OUT=$USB/K7-CCNC/${STAMP:-run$$}
mkdir "$USB/K7-CCNC" 2>/dev/null
mkdir "$OUT" "$OUT/apk" "$OUT/code" "$OUT/shots" "$OUT/info" || exit 1
toast "순정 화면 자료를 복사합니다. USB를 빼지 마세요"

BB=
for b in "$R/system/bin/busybox" "$R/system/xbin/busybox" "$R/data/nemesis/bin/busybox"; do
    [ -x "$b" ] && { BB=$b; break; }
done
[ -n "$BB" ] || { say "busybox 없음"; toast "중단: busybox가 없습니다"; exit 1; }
size() { set -- $("$BB" ls -ln "$1" 2>/dev/null); print -r -- "${5:-0}"; }

# 정보
{
    for p in ro.build.display.id ro.build.version.release ro.build.version.sdk ro.sf.lcd_density ro.board.platform; do
        print -r -- "$p=$(getprop "$p" 2>/dev/null)"
    done
    wm size; wm density
} > "$OUT/info/screen.txt" 2>&1
dumpsys window displays > "$OUT/info/displays.txt" 2>&1
pm list packages -f > "$OUT/info/packages.txt" 2>&1
ls -l "$R/system/app" "$R/system/priv-app" "$R/system/framework" "$R/system/fonts" "$R/vendor/overlay" \
    > "$OUT/info/files.txt" 2>&1
while read -r _ m _; do
    case "$m" in /system/*) print -r -- "$m" ;; esac
done < "${MOUNTS:-/proc/mounts}" > "$OUT/info/overlaid.txt"   # 다른 패키지가 덮어 둔 파일: 순정이 아니다

# 고르기: "폴더|원본"
LIST=$OUT/info/picked.txt; : > "$LIST"
need=0
pick() { # <폴더> <원본>
    [ -f "$2" ] || return 0
    s=$(size "$2")
    if [ "$s" -gt "$MAXFILE" ]; then say "커서 뺌: $s $2"; return 0; fi
    need=$((need + s / 1024 + 1))
    print -r -- "$1|$2" >> "$LIST"
}
for f in "$R"/system/app/*.apk "$R"/system/priv-app/*.apk "$R"/system/framework/*.apk "$R"/vendor/overlay/*.apk; do
    pick apk "$f"
done
for f in "$R"/system/app/*.odex "$R"/system/priv-app/*.odex; do
    case "${f##*/}" in *Home*|*Launcher*|*SystemUI*) pick code "$f" ;; esac
done
count=0; while read -r _; do count=$((count + 1)); done < "$LIST"
say "고른 파일 $count 개, $((need / 1024)) MB"
[ "$count" -gt 0 ] || { toast "중단: 복사할 앱을 찾지 못했습니다"; exit 1; }

free=$("$BB" df -k "$USB" 2>/dev/null | while read -r l; do
    set -- $l; while [ $# -gt 0 ]; do case "$1" in [0-9]*%) print -r -- "$p"; break ;; esac; p=$1; shift; done
done)
case "$free" in ''|*[!0-9]*) say "남은 공간을 알 수 없음" ;; *)
    if [ "$free" -lt $((need + 102400)) ]; then
        say "공간 부족: 남은 $free KB, 필요 $((need + 102400)) KB"
        toast "중단: USB 공간이 $(((need + 102400) / 1024)) MB 필요합니다"; exit 1
    fi ;;
esac

# 복사하고 크기를 맞춰 본다
bad=0
while IFS='|' read -r d f; do
    t=$OUT/$d/${f##*/}
    "$BB" cp "$f" "$t" 2>> "$OUT/log.txt" && [ "$(size "$f")" = "$(size "$t")" ] || { bad=$((bad + 1)); say "복사 실패: $f"; }
done < "$LIST"
sync
say "복사 끝, 실패 $bad 개"
[ "$bad" -eq 0 ] || toast "파일 $bad 개를 복사하지 못했습니다. log.txt에 적었습니다"

toast "이제 $((SHOTS * GAP / 60))분 동안 화면을 찍습니다. 홈, 지도, 미디어, 설정을 차례로 열어 주세요"
# busybox setsid에 sh라고만 쓰면 busybox 안의 다른 셸이 뜰 수 있어 차의 셸을 경로로 부른다
set -- "$R/system/bin/sh" "$USB/NEMESIS.sh" shots "$OUT"
"$BB" setsid true >/dev/null 2>&1 && set -- "$BB" setsid "$@"
"$@" </dev/null >/dev/null 2>&1 &
[ "$bad" -eq 0 ]
