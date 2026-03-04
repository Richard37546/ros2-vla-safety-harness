#!/usr/bin/env bash
set -e
PKGXML="/root/ros2_ws_real/src/robot_orchestrator_v03/package.xml"

if [[ ! -f "$PKGXML" ]]; then
  echo "[FATAL] not found: $PKGXML"
  exit 2
fi

# if already has build_type, do nothing
if grep -q "<build_type>ament_python</build_type>" "$PKGXML"; then
  echo "[OK] build_type already set in package.xml"
  exit 0
fi

# Insert <export> block before </package>
# (package.xml format=3 compatible)
tmp="$(mktemp)"
awk '
  BEGIN{inserted=0}
  /<\/package>/ && inserted==0 {
    print "  <export>"
    print "    <build_type>ament_python</build_type>"
    print "  </export>"
    inserted=1
  }
  {print}
' "$PKGXML" > "$tmp"
mv "$tmp" "$PKGXML"

echo "[OK] patched package.xml with build_type=ament_python"
echo "---- tail ----"
tail -n 20 "$PKGXML"
