#!/bin/sh
# tools/collect-ui를 가짜 차에서 돌려 본다. 필요한 것: mksh(차의 셸과 같은 계열), busybox
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$T/bin" "$T/car/system/app" "$T/car/system/priv-app" "$T/car/system/framework" "$T/car/system/xbin" "$T/car/system/bin" "$T/car/data"
ln -s "$(command -v busybox)" "$T/car/system/xbin/busybox"
ln -s "$(command -v mksh)" "$T/car/system/bin/sh"
for c in getprop wm pm; do printf '#!/bin/sh\necho "%s $*"\n' $c > "$T/bin/$c"; done
printf '#!/bin/sh\necho "  mCurrentFocus=Window{1 u0 com.example/.Home}"\n' > "$T/bin/dumpsys"
printf '#!/bin/sh\necho "$*" >> "%s/toasts"\n' "$T" > "$T/bin/am"
printf '#!/bin/sh\necho png > "$2"\n' > "$T/bin/screencap"
chmod +x "$T"/bin/*
echo home > "$T/car/system/app/Test Home.apk"; echo code > "$T/car/system/app/Test Home.odex"
echo radio > "$T/car/system/app/Radio.apk"; echo code > "$T/car/system/app/Radio.odex"
echo res > "$T/car/system/framework/framework-res.apk"; echo secret > "$T/car/data/contacts.db"
head -c 5000 /dev/zero > "$T/car/system/priv-app/Big.apk"
echo "tmpfs /system/app/Radio.apk ext4 ro 0 0" > "$T/mounts"
( cd "$T/car" && find . -type f -exec md5sum {} + | sort ) > "$T/before"

run() { # <이름> [변수=값...]
    U=$T/$1; shift; mkdir "$U"; cp "$here"/tools/collect-ui/NEMESIS.* "$U/"
    ( cd "$U" && env PATH="$T/bin:$PATH" R="$T/car" MOUNTS="$T/mounts" SHOTS=3 GAP=0 MAXFILE=4000 "$@" mksh ./NEMESIS.sh )
}
run ok || fail "정상 실행이 실패로 끝남"
grep -q "공간을 알 수 없음" "$U"/K7-CCNC/*/log.txt && fail "남은 공간을 읽지 못함"
i=0; while ! grep -q "끝났습니다" "$T/toasts"; do i=$((i+1)); [ $i -lt 50 ] || fail "화면 찍기가 끝나지 않음"; sleep 0.1; done
O=$(echo "$U"/K7-CCNC/*)
cmp "$O/apk/Test Home.apk" "$T/car/system/app/Test Home.apk" || fail "빈칸 있는 이름"
[ -f "$O/apk/framework-res.apk" ] || fail "framework-res 없음"
[ -f "$O/code/Test Home.odex" ] || fail "홈 odex 없음"
[ ! -e "$O/code/Radio.odex" ] || fail "필요 없는 odex가 들어감"
[ ! -e "$O/apk/Big.apk" ] || fail "큰 파일이 들어감"
grep -q "커서 뺌.*Big.apk" "$O/log.txt" || fail "큰 파일을 적지 않음"
[ "$(cat "$O/info/overlaid.txt")" = /system/app/Radio.apk ] || fail "덮어 둔 파일 목록"
[ "$(ls "$O"/shots/*.png | wc -l)" -eq 3 ] || fail "화면 장수"
[ "$(grep -c com.example/.Home "$O/shots/windows.txt")" -eq 3 ] || fail "창 이름"
! grep -rq secret "$O" || fail "/data를 읽음"

# 공간 부족: 아무것도 복사하지 않고 멈춘다
printf '#!/bin/sh\n[ "$1" = df ] && { echo "Filesystem 1K-blocks Used Available Use%% Mounted on"; echo "/dev/sda1 100 90 10 90%% /usb"; exit; }\nexec %s "$@"\n' "$(command -v busybox)" > "$T/bb"
rm "$T/car/system/xbin/busybox"; cp "$T/bb" "$T/car/system/xbin/busybox"; chmod +x "$T/car/system/xbin/busybox"
if run full; then fail "공간 부족인데 성공으로 끝남"; fi
[ -z "$(ls "$U"/K7-CCNC/*/apk)" ] || fail "공간 부족인데 복사함"
rm "$T/car/system/xbin/busybox"
if run nobb; then fail "busybox가 없는데 성공으로 끝남"; fi

( cd "$T/car" && find . -type f -exec md5sum {} + | sort ) | cmp - "$T/before" || fail "차의 파일이 바뀜"
echo "collect-ui: ok"
