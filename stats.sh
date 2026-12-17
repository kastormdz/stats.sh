#!/bin/bash
#
# stats.sh - Sistema de monitoreo ligero para servidores Linux
# Versión: 2.2
# Autor: Cristian Gimenez <cgimenez@gmail.com>
# https://github.com/kastormdz/stats.sh
#

case "${LANG:-}" in
  es*) IDIOMA=es ;;
  *) IDIOMA=en ;;
esac

if [ "$IDIOMA" = es ]; then
  L_ERR_BASH="Error: stats.sh requiere bash >= 3.2"
  L_USAGE_HEAD="Uso:"
  L_USAGE_OPTS="[OPCIONES]"
  L_OPT_HEAD="Opciones:"
  L_D_ANSIBLE="Modo compatible con Ansible (output simple)"
  L_D_JSON="Salida en formato JSON"
  L_D_NOCOLOR="Desactivar colores"
  L_D_WIDTH="Ajustar ancho del recuadro (40-200, default: 80)"
  L_D_VERBOSE="Mostrar información de depuración"
  L_D_FAST="Modo rápido: omite versiones y chequeo de fallidos"
  L_D_HELP="Mostrar esta ayuda"
  L_ERR_WIDTH="Error: --width debe ser un número entre 40 y 200"
  L_ERR_OPT="Opción desconocida:"
  L_UNKNOWN_DATE="desconocida"
  L_YSUF="a"
  L_T_SISTEMA="SISTEMA"
  L_T_ESTADO="ESTADO"
  L_T_RED="RED"
  L_T_ALMAC="ALMACENAMIENTO"
  L_T_SERV="SERVICIOS"
  L_T_VER="VERSIONES"
  L_INST="Inst.:"
  L_MHZ="Mhz"
  L_CPU_USE="Uso CPU"
  L_LOAD_PRE="Carga (Load "
  L_MEM="Memoria RAM"
  L_FREE="Disp:"
  L_MORE="más"
  L_IOWAIT="I/O Wait (Disco)"
  L_USERS="Usuarios Logueados:"
  L_FAILED="Servicios Fallidos:"
  L_IFACE="Placa:"
  L_RX="Recibido:"
  L_TX="Enviado:"
  L_CONN="Conexiones:"
  L_ERRORS="Errores:"
  L_W_FS_MID="al"
  L_W_FS_END="usado!"
  L_W_PROC="Exceso de procesos:"
  L_W_CONN="Exceso de conexiones:"
  L_W_LIM="Límite:"
else
  L_ERR_BASH="Error: stats.sh requires bash >= 3.2"
  L_USAGE_HEAD="Usage:"
  L_USAGE_OPTS="[OPTIONS]"
  L_OPT_HEAD="Options:"
  L_D_ANSIBLE="Ansible-compatible mode (plain output)"
  L_D_JSON="JSON output"
  L_D_NOCOLOR="Disable colors"
  L_D_WIDTH="Set box width (40-200, default: 80)"
  L_D_VERBOSE="Show debug info"
  L_D_FAST="Fast mode: skip versions and failed-services check"
  L_D_HELP="Show this help"
  L_ERR_WIDTH="Error: --width must be a number between 40 and 200"
  L_ERR_OPT="Unknown option:"
  L_UNKNOWN_DATE="unknown"
  L_YSUF="y"
  L_T_SISTEMA="SYSTEM"
  L_T_ESTADO="STATUS"
  L_T_RED="NETWORK"
  L_T_ALMAC="STORAGE"
  L_T_SERV="SERVICES"
  L_T_VER="VERSIONS"
  L_INST="Install:"
  L_MHZ="MHz"
  L_CPU_USE="CPU Usage"
  L_LOAD_PRE="Load ("
  L_MEM="Memory"
  L_FREE="Avail:"
  L_MORE="more"
  L_IOWAIT="I/O Wait (Disk)"
  L_USERS="Logged Users:"
  L_FAILED="Failed Services:"
  L_IFACE="NIC:"
  L_RX="Received:"
  L_TX="Sent:"
  L_CONN="Connections:"
  L_ERRORS="Errors:"
  L_W_FS_MID="at"
  L_W_FS_END="used!"
  L_W_PROC="Too many processes:"
  L_W_CONN="Too many connections:"
  L_W_LIM="Limit:"
fi

if [ -z "${BASH_VERSION:-}" ]; then
  if command -v bash >/dev/null 2>&1; then
    exec bash "$0" "$@"
  else
    echo "$L_ERR_BASH" >&2
    exit 1
  fi
fi

export LC_NUMERIC=C

WIDTH=80
ANSIBLE=0
JSON=0
COLOR=1
VERBOSE=0
FAST=0
LIMITE_PROC=${STATS_MAX_PROC:-300}
LIMITE_CONX=${STATS_MAX_CONN:-200}
MAX_SVC_PORTS=${STATS_MAX_SVC_PORTS:-12}
case "$LIMITE_PROC" in ''|*[!0-9]*) LIMITE_PROC=300;; *) LIMITE_PROC=$((10#$LIMITE_PROC));; esac
case "$LIMITE_CONX" in ''|*[!0-9]*) LIMITE_CONX=200;; *) LIMITE_CONX=$((10#$LIMITE_CONX));; esac
case "$MAX_SVC_PORTS" in ''|*[!0-9]*) MAX_SVC_PORTS=12;; *) MAX_SVC_PORTS=$((10#$MAX_SVC_PORTS));; esac

log_debug() { [ "$VERBOSE" -eq 1 ] && echo "[DEBUG] $*" >&2; }

init_colors() {
  if [ "$COLOR" -eq 1 ]; then
    VERDE='\033[0;32m'
    ROJO='\033[0;31m'
    BOLD='\033[1m'
    AZUL='\033[0;34m'
    BLANCO='\033[0;37m'
    NC='\033[0m'
  else
    VERDE='' ROJO='' BOLD='' AZUL='' BLANCO='' NC=''
  fi
}

strip_ansi() {
  local s="$1" e code
  printf -v s '%b' "$s"
  e=$'\e'
  for code in '[0m' '[1m' '[0;32m' '[0;31m' '[0;34m' '[0;37m'; do
    s=${s//"$e$code"/}
  done
  STRIPPED=$s
}

# --- Ancho visible y limites de caracter ---------------------------------------
# bash cuenta BYTES cuando el locale activo no es UTF-8 (LANG=C en un server, o un
# *.UTF-8 que no esta generado en el sistema: glibc cae a C). Eso rompe dos cosas:
# la medicion del ancho (los bloques █░ pesan 3 bytes) y el corte del wrap, que
# parte un caracter al medio y deja bytes invalidos en la salida. Se detecta el modo
# real (no el nombre del locale) y se compensa.
_mb_probe='█'
if [ "${#_mb_probe}" -eq 3 ]; then BYTE_MODE=1; else BYTE_MODE=0; fi
CONT_BYTES=""
if [ "$BYTE_MODE" -eq 1 ]; then
  _i=128
  while [ "$_i" -le 191 ]; do
    CONT_BYTES="$CONT_BYTES$(printf '%b' "\\$(printf '%03o' "$_i")")"
    _i=$((_i + 1))
  done
fi

# Longitud VISIBLE (caracteres, no bytes) de $1, sin color y con los bloques contados
# como uno. En modo bytes se descuentan los bytes de continuacion UTF-8.
# Deja el resultado en VIS_LEN (sin subshell: vis_len se llama en el camino caliente).
vis_len() {
  local s i len j n=0 cb
  strip_ansi "$1"
  s=$STRIPPED
  s="${s//█/X}"
  s="${s//░/X}"
  s="${s//─/X}"
  s="${s//│/X}"
  if [ "$BYTE_MODE" -eq 0 ]; then
    VIS_LEN=${#s}
    return
  fi
  len=${#s}
  i=0
  while [ "$i" -lt "$len" ]; do
    j=$((i + 1))
    while [ "$j" -lt "$len" ]; do
      cb="${s:$j:1}"
      case "$CONT_BYTES" in
      *"$cb"*) j=$((j + 1)) ;;
      *) break ;;
      esac
    done
    i=$j
    n=$((n + 1))
  done
  VIS_LEN=$n
}

# Retrocede $2 hasta el inicio de un caracter en $1 (evita partir uno al cortar).
char_start() {
  local s="$1" pos="$2" cb
  if [ "$BYTE_MODE" -eq 0 ]; then
    printf '%d' "$pos"
    return
  fi
  while [ "$pos" -gt 0 ]; do
    cb="${s:$pos:1}"
    case "$CONT_BYTES" in
    *"$cb"*) pos=$((pos - 1)) ;;
    *) break ;;
    esac
  done
  printf '%d' "$pos"
}

usage() {
  echo "$L_USAGE_HEAD $0 $L_USAGE_OPTS"
  echo "$L_OPT_HEAD"
  echo "  -a, --ansible    $L_D_ANSIBLE"
  echo "  -j, --json       $L_D_JSON"
  echo "  -n, --no-color   $L_D_NOCOLOR"
  echo "  -w, --width N    $L_D_WIDTH"
  echo "  -v, --verbose    $L_D_VERBOSE"
  echo "  -f, --fast       $L_D_FAST"
  echo "  -h, --help       $L_D_HELP"
  exit "${1:-0}"
}

while [[ "$#" -gt 0 ]]; do
  case $1 in
  -a | --ansible | 1 | ansible | ANSIBLE)
    ANSIBLE=1
    shift
    ;;
  -j | --json)
    JSON=1
    shift
    ;;
  -n | --no-color)
    COLOR=0
    shift
    ;;
  -v | --verbose)
    VERBOSE=1
    shift
    ;;
  -f | --fast)
    FAST=1
    shift
    ;;
  -w | --width)
    if [[ "$2" =~ ^[0-9]+$ ]]; then
      # bash y printf interpretan 040 como octal (y 0080 revienta): normalizar a decimal.
      _w=${2#"${2%%[!0]*}"}
      _w=${_w:-0}
      if [ "${#_w}" -le 3 ] && [ "$_w" -ge 40 ] && [ "$_w" -le 200 ]; then
        WIDTH=$_w
        shift 2
        continue
      fi
    fi
    echo "$L_ERR_WIDTH" >&2
    exit 1
    ;;
  -h | --help) usage ;;
  *)
    echo "$L_ERR_OPT $1" >&2
    usage 1
    ;;
  esac
done

init_colors

get_service_version() {
  local cmd="$1"
  local bin

  if [ "$cmd" = "master" ] || [ "$cmd" = "Postfix" ]; then
    if command -v postconf >/dev/null 2>&1; then
      local v
      v=$(postconf -d mail_version 2>/dev/null | cut -d= -f2 | xargs)
      [ -n "$v" ] && {
        echo "$v"
        return 0
      }
    fi
  fi

  bin=$(command -v "$cmd" 2>/dev/null)
  [ -z "$bin" ] && [ "$cmd" != "java" ] && return 1

  local ver=""

  if [ "$cmd" = "java" ] || [ "$cmd" = "Tomcat" ]; then
    if command -v tomcat >/dev/null 2>&1; then
      ver=$(tomcat version 2>/dev/null | grep "Server number" | cut -d: -f2 | xargs)
      [ -n "$ver" ] && {
        echo "$ver"
        return 0
      }
    fi
    local t_home="${TOMCAT_HOME:-}"
    if [ -n "$t_home" ] && [ -d "$t_home" ]; then
      local t_jar="${CATALINA_JAR:-$t_home/lib/catalina.jar}"
      if [ ! -f "$t_jar" ] && [ -z "${CATALINA_JAR:-}" ]; then
        t_jar=$(find "$t_home" -maxdepth 3 -name "catalina.jar" 2>/dev/null | head -n1)
      fi
      if [ -f "$t_jar" ]; then
        ver=$("${bin:-java}" -cp "$t_jar" org.apache.catalina.util.ServerInfo 2>/dev/null | grep "Server number" | cut -d: -f2 | xargs)
        [ -n "$ver" ] && {
          echo "$ver"
          return 0
        }
      fi
    fi
  fi

  [ -z "$bin" ] && return 1

  if command -v dpkg-query >/dev/null 2>&1; then
    local pkg
    pkg=$(dpkg-query -S "$bin" 2>/dev/null | awk -F: '{print $1}' | head -n1)
    if [ -n "$pkg" ]; then
      ver=$(dpkg-query -W -f='${Version}\n' "$pkg" 2>/dev/null)
    fi
  elif command -v rpm >/dev/null 2>&1; then
    ver=$(rpm -qf --qf '%{VERSION}\n' "$bin" 2>/dev/null | head -n1)
  elif command -v pacman >/dev/null 2>&1; then
    ver=$(pacman -Qo "$bin" 2>/dev/null | awk '{print $NF}')
  fi

  if [ -z "$ver" ] || [[ "$ver" == *"not owned"* ]] || [[ "$ver" == *"no package"* ]]; then
    if [ "$cmd" = "java" ]; then
      ver=$("$bin" -version 2>&1 | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
    else
      ver=$("$bin" -v 2>&1 || "$bin" --version 2>&1 || "$bin" -V 2>&1)
      ver=$(echo "$ver" | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
    fi
  fi

  if [ -n "$ver" ]; then
    if [[ "$ver" =~ ^[0-9]+:(.*) ]]; then ver="${BASH_REMATCH[1]}"; fi
    printf '%s\n' "$ver"
  else
    echo "N/A"
  fi
}

detect_install_date() {
  if [ -f /var/lib/cloud/instance/boot-finished ]; then
    stat -c %y /var/lib/cloud/instance/boot-finished 2>/dev/null | cut -d' ' -f1
    return
  fi
  if [ -f /var/log/cloud-init.log ]; then
    head -n1 /var/log/cloud-init.log 2>/dev/null | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}'
    return
  fi
  if [ -f /root/anaconda-ks.cfg ]; then
    stat -c %y /root/anaconda-ks.cfg 2>/dev/null | cut -d' ' -f1
    return
  fi
  if [ -f /var/log/pacman.log ]; then
    head -n1 /var/log/pacman.log 2>/dev/null | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -n1
    return
  fi
  local rpm_date=""
  if command -v rpm >/dev/null 2>&1; then
    rpm_date=$(LC_ALL=C rpm -q --qf '%{INSTALLTIME:date}\n' basesystem 2>/dev/null | awk '
      BEGIN {
        m["Jan"]="01"; m["Feb"]="02"; m["Mar"]="03"; m["Apr"]="04";
        m["May"]="05"; m["Jun"]="06"; m["Jul"]="07"; m["Aug"]="08";
        m["Sep"]="09"; m["Oct"]="10"; m["Nov"]="11"; m["Dec"]="12";
      }
      {
        # rpm puede devolver "Wed Mar  4 12:38:46 2015" o "Wed 04 Mar 2015 12:38:46".
        # Aceptar ambos formatos; el parser anterior solo entendia el segundo.
        if ($2 in m) { day=$3; mon=m[$2]; year=$5 }
        else if ($3 in m) { day=$2; mon=m[$3]; year=$4 }
        else next
        if (year !~ /^[0-9]+$/ || day !~ /^[0-9]+$/) next
        printf "%04d-%s-%02d\n", year, mon, day
        exit
      }')
  fi
  if [ -n "$rpm_date" ]; then
    echo "$rpm_date"
    return
  fi
  if [ -d /var/log/installer ]; then
    stat -c %y /var/log/installer 2>/dev/null | cut -d' ' -f1
    return
  fi
  ls -lct --time-style=long-iso /etc 2>/dev/null | tail -1 | awk '{print $6}'
}

collect_system_info() {
  HOSTNAME=$(hostname 2>/dev/null || uname -n 2>/dev/null || echo "unknown")
  OS=$(grep PRETTY /etc/os-release 2>/dev/null | cut -d= -f2 | sed 's/\"//g')
  [ -z "$OS" ] && OS=$(cat /etc/redhat-release 2>/dev/null || cat /etc/centos-release 2>/dev/null || cat /etc/system-release 2>/dev/null || echo "Unknown")
  VERSION=$(uname -sr 2>/dev/null || echo "Unknown")
  UPTIME_S=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
  case "$UPTIME_S" in ''|*[!0-9]*) UPTIME_S=0;; esac
  UPTIME_D=$((UPTIME_S / 86400))
  UPTIME_H=$((UPTIME_S % 86400 / 3600))
  UPTIME_M=$((UPTIME_S % 3600 / 60))
  UPTIME="${UPTIME_D}d ${UPTIME_H}h ${UPTIME_M}m"
  LAST_REBOOT=$(uptime -s 2>/dev/null | cut -d: -f1,2)
  [ -z "$LAST_REBOOT" ] && LAST_REBOOT=$(who -b 2>/dev/null | awk '{print $3, $4}')
  LAST_REBOOT=$(printf '%s' "$LAST_REBOOT" | xargs 2>/dev/null || printf '%s' "$LAST_REBOOT")
  [ -z "$LAST_REBOOT" ] && LAST_REBOOT="$L_UNKNOWN_DATE"
  USERS=$(LC_ALL=C uptime 2>/dev/null | grep -oE '[0-9]+ users?' | grep -oE '[0-9]+' | head -n1)
  [ -z "$USERS" ] && USERS=0
  INSTALADO=$(detect_install_date)
  FECINS=$(printf '%s' "$INSTALADO" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -n1)
  [ -z "$FECINS" ] && FECINS="$L_UNKNOWN_DATE"
  ACTUAL_DATE=$(date +%Y-%m-%d)
  if [ "$FECINS" = "$L_UNKNOWN_DATE" ]; then
    ANTIGUEDAD="?"
  else
    ANTIGUEDAD=$(awk -v d1="$FECINS" -v d2="$ACTUAL_DATE" -v ys="$L_YSUF" 'BEGIN {
        split(d1, a, "-"); split(d2, b, "-");
        y = b[1] - a[1]; m = b[2] - a[2];
        if (b[3] < a[3]) m--;
        if (m < 0) { y--; m += 12; }
        if (y > 0) printf "%d%s", y, ys;
        else printf "%dm", m;
    }')
  fi
}

collect_cpu_info() {
  local _cpu
  _cpu=$(awk '/model name[ \t]*:/ {sub(/.*: /,""); p=$0} p == "" && /^[Mm]odel[ \t]*:/ {sub(/.*: /,""); p=$0} /cpu MHz/ {sub(/.*: /,""); sub(/\..*/,""); m=$0} END {print p; print m}' /proc/cpuinfo 2>/dev/null)
  case "$_cpu" in
    *$'\n'*) PROC=${_cpu%%$'\n'*}; MHZ=${_cpu#*$'\n'}; MHZ=${MHZ%%$'\n'*};;
    *) PROC=$_cpu; MHZ="";;
  esac
  [ -z "$PROC" ] && PROC=$(uname -m 2>/dev/null || echo "unknown")
  CORES=$(nproc 2>/dev/null)
  [ -z "$CORES" ] && CORES=$(grep -c ^processor /proc/cpuinfo 2>/dev/null)
  case "$CORES" in ''|*[!0-9]*) CORES=1;; esac
  [ "$CORES" -lt 1 ] && CORES=1
  LOAD=$(awk '{print $1}' /proc/loadavg 2>/dev/null)
  [ -z "$LOAD" ] && LOAD=0
  local _pids=(/proc/[0-9]*)
  if [ "${#_pids[@]}" -eq 1 ] && [ ! -e "${_pids[0]}" ]; then PS_COUNT=0; else PS_COUNT=${#_pids[@]}; fi
}

collect_memory_info() {
  MEMTOTAL="" MEMUSED="" MEMFREE="" MEMFREE_RAW=""
  # Primario: /proc/meminfo (MemAvailable desde Linux 3.14). MEMFREE = disponible real,
  # MEMFREE_RAW = libre crudo. Usar el "libre" de free como disponible miente con cache alto.
  if [ -r /proc/meminfo ]; then
    read -r MEMTOTAL MEMUSED MEMFREE MEMFREE_RAW <<<"$(awk '
      /^MemTotal:/ {t=int($2/1024)}
      /^MemAvailable:/ {a=int($2/1024)}
      /^MemFree:/ {f=int($2/1024)}
      /^Buffers:/ {b=$2}
      /^Cached:/ {c=$2}
      END {
        if (a == "") a = int((f*1024 + b + c)/1024)
        if (t != "" && a > t) a = t
        if (t != "") printf "%d %d %d %d", t, t - a, a, f
      }' /proc/meminfo 2>/dev/null)"
  fi
  if [ -z "$MEMTOTAL" ]; then
    read -r MEMTOTAL MEMUSED MEMFREE MEMFREE_RAW <<<"$(free -m 2>/dev/null | grep Mem: | awk '{print $2, $3, $4, $4}')"
  fi
  case "$MEMTOTAL" in ''|*[!0-9]*) MEMTOTAL=0;; esac
  case "$MEMUSED" in ''|*[!0-9]*) MEMUSED=0;; esac
  case "$MEMFREE" in ''|*[!0-9]*) MEMFREE=0;; esac
  case "$MEMFREE_RAW" in ''|*[!0-9]*) MEMFREE_RAW=$MEMFREE;; esac
  if [ "$MEMTOTAL" -gt 0 ] 2>/dev/null; then
    MEM_PERC=$((MEMUSED * 100 / MEMTOTAL))
  else
    MEM_PERC=0
  fi
}

human_bytes() {
  awk -v b="${1:-0}" 'BEGIN {
    if (b >= 1099511627776) printf "%.2f TiB", b / 1099511627776;
    else if (b >= 1073741824) printf "%.2f GiB", b / 1073741824;
    else if (b >= 1048576) printf "%.2f MiB", b / 1048576;
    else if (b >= 1024) printf "%.2f KiB", b / 1024;
    else printf "%d B", b;
  }'
}

collect_network_info() {
  IFACE=""; IP=""
  # 1) ip (iproute2): presente en practicamente todo Linux moderno
  if command -v ip >/dev/null 2>&1; then
    read -r IFACE IP <<<"$(ip -4 addr show 2>/dev/null | awk '/inet / && !/127.0.0.1/ {print $NF, $2; exit}')"
  fi
  # 2) ifconfig (net-tools): opcional y cada vez mas raro, solo si 'ip' no dio resultado
  if [ -z "$IFACE" ] && command -v ifconfig >/dev/null 2>&1; then
    read -r IFACE IP <<<"$(ifconfig 2>/dev/null | awk '/^[^ ]/ {iface=$1; sub(/:$/, "", iface)} /inet / && $0 !~ /127\.0\.0\.1/ {for (i=1; i<=NF; i++) {ip=$i; sub(/^addr:/, "", ip); if (ip ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {print iface, ip; exit}}}')"
  fi
  # 3) Sin binarios externos: interfaz desde /proc/net/route (ruta default) + IP desde
  #    /proc/net/fib_trie validada contra la subred de ESA interfaz (evita devolver una
  #    IP de Tailscale/VPN o de un bridge de Docker, que tambien son locales).
  if [ -z "$IFACE" ] && [ -r /proc/net/route ]; then
    read -r IFACE IP <<<"$(awk '
      function lehex(ip,   a, n) {
        n = split(ip, a, ".")
        if (n != 4) return ""
        return sprintf("%02X%02X%02X%02X", a[4], a[3], a[2], a[1])
      }
      function fbits(mask,   i, c, k) {
        k = 0
        for (i = length(mask); i >= 1; i--) {
          c = substr(mask, i, 1)
          if (c == "F" || c == "f") k++
          else break
        }
        return k
      }
      FNR == NR {
        if (FNR == 1) next
        nroute++
        r_if[nroute] = $1
        r_dest[nroute] = $2
        r_mask[nroute] = $8
        if ($2 == "00000000" && def == "") def = $1
        next
      }
      /^[[:space:]]*[|]-- / { cand = $2 }
      /\/32 host LOCAL/ {
        if (cand ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && cand !~ /^127\./ && cand != "0.0.0.0") {
          ncand++
          cands[ncand] = cand
        }
        cand = ""
      }
      END {
        if (def == "") exit
        for (c = 1; c <= ncand; c++) {
          cl = lehex(cands[c])
          if (cl == "") continue
          for (r = 1; r <= nroute; r++) {
            if (r_if[r] != def || r_dest[r] == "00000000" || r_mask[r] == "00000000") continue
            k = fbits(r_mask[r])
            if (k <= 0) continue
            if (substr(cl, length(cl) - k + 1) == substr(r_dest[r], length(r_dest[r]) - k + 1)) {
              print def, cands[c] "/" (k * 4)
              exit
            }
          }
        }
        print def
      }' /proc/net/route /proc/net/fib_trie 2>/dev/null)"
  fi
  if [ -n "$IFACE" ]; then
    IFACE_CLEAN=${IFACE//:/}
    read -r RX_BYTES TX_BYTES RX_ERRS TX_ERRS <<< \
      "$(awk -v iface="$IFACE_CLEAN" '$1 == iface":" {gsub(/:/," "); print $2, $10, $4, $12}' /proc/net/dev 2>/dev/null)"
    RX_HUMAN=$(human_bytes "$RX_BYTES")
    TX_HUMAN=$(human_bytes "$TX_BYTES")
    if command -v ss >/dev/null 2>&1; then
      CONEXIONES=$(ss -tun 2>/dev/null | awk 'NR>1 && $0 !~ /LISTEN/ {c++} END{print c+0}')
    elif command -v netstat >/dev/null 2>&1; then
      CONEXIONES=$(netstat -tun 2>/dev/null | awk 'NR>2 && $0 !~ /LISTEN/ {c++} END{print c+0}')
    else
      CONEXIONES=0
    fi
  fi
}

collect_data() {
  collect_system_info
  collect_cpu_info
  collect_memory_info
  collect_network_info
  CONEXIONES=${CONEXIONES:-0}
  RX_ERRS=${RX_ERRS:-0}
  TX_ERRS=${TX_ERRS:-0}

  log_debug "CPU: $PROC | Cores: $CORES | Load: $LOAD"
  log_debug "Memory: ${MEMTOTAL:-0}MB total, ${MEM_PERC:-0}% used"
  log_debug "Network: ${IFACE:-none} @ ${IP:-none}"
  log_debug "Install date: ${FECINS:-unknown} (${ANTIGUEDAD:-unknown})"

  CPU_1=$(head -n1 /proc/stat)
  STATS_TMPDIR=$(mktemp -d 2>/dev/null || { mkdir -p "/tmp/stats.$$" && printf '%s' "/tmp/stats.$$"; })
  _stats_cleanup() {
    trap - EXIT INT TERM
    rm -rf "$STATS_TMPDIR" 2>/dev/null
    if [ "$JSON" -eq 0 ] && [ "$ANSIBLE" -eq 0 ]; then
      [ -t 1 ] && tput cnorm 2>/dev/null
    fi
  }
  trap '_stats_cleanup' EXIT
  trap '_stats_cleanup; exit 130' INT
  trap '_stats_cleanup; exit 143' TERM

  TOMCAT_HOME=""
  CATALINA_JAR=""
  export TOMCAT_HOME CATALINA_JAR

  {
    if command -v ss >/dev/null 2>&1; then
      ss -plunt 2>/dev/null | awk '
        BEGIN { while ((getline < "/etc/services") > 0) { if (index($2, "/") > 0) { split($2, p, "/"); if (!(p[1] in svc_map)) svc_map[p[1]] = $1; } } }
        NR>1 {
            n=split($5, a, ":"); port=a[n];
            name="unknown";
            # Con -p, un socket compartido lista varios procesos: users:(("nginx",pid=1,...),("nginx",pid=2,...)).
            # Tomar solo el primer nombre entre comillas; el rango anterior (primera..ultima) los pegaba todos.
            tmp="";
            if (match($0, /"[^"]*"/)) tmp=substr($0, RSTART+1, RLENGTH-2);
            if (tmp != "") name=tmp;
            else if (port in svc_map) name=svc_map[port];

            if (!((name "_" port) in seen)) {
                services[name] = (services[name] ? services[name] "," port : port);
                seen[name "_" port] = 1
            }
        } END { for (s in services) print s ":" services[s]; }' | sort -u >"$STATS_TMPDIR/services"
    elif command -v netstat >/dev/null 2>&1; then
      netstat -plunt 2>/dev/null | awk '
        BEGIN { while ((getline < "/etc/services") > 0) { if (index($2, "/") > 0) { split($2, p, "/"); if (!(p[1] in svc_map)) svc_map[p[1]] = $1; } } }
        NR>2 {
            n=split($4, a, ":"); port=a[n];
            name="unknown";
            if ($1 ~ /^tcp/) prog=$7; else prog=$6;
            slashidx=index(prog, "/");
            if (slashidx > 1) {
                tmp=substr(prog, slashidx + 1);
                cut=0; sp=index(tmp, " "); sl2=index(tmp, "/");
                if (sp > 0) cut=sp;
                if (sl2 > 0 && (cut == 0 || sl2 < cut)) cut=sl2;
                if (cut > 0) tmp=substr(tmp, 1, cut - 1);
                if (tmp != "" && tmp != "-") name=tmp;
            }
            if (name == "unknown" && (port in svc_map)) name=svc_map[port];

            if (!((name "_" port) in seen)) {
                services[name] = (services[name] ? services[name] "," port : port);
                seen[name "_" port] = 1
            }
        } END { for (s in services) print s ":" services[s]; }' | sort -u >"$STATS_TMPDIR/services"
    else
      : >"$STATS_TMPDIR/services"
    fi

    if [ "$FAST" -eq 1 ]; then
      grep -v '^unknown:' "$STATS_TMPDIR/services" >"$STATS_TMPDIR/services_new" 2>/dev/null || : >"$STATS_TMPDIR/services_new"
      : >"$STATS_TMPDIR/service_versions"
      mv "$STATS_TMPDIR/services_new" "$STATS_TMPDIR/services"
    else
      : >"$STATS_TMPDIR/services_new"
      : >"$STATS_TMPDIR/service_versions"
      _svc_idx=0
      _tomcat_checked=0
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        svc_name="${line%%:*}"
        svc_ports="${line#*:}"
        [ "$svc_name" = "unknown" ] && continue

        _final_name="$svc_name"
        if [ "$svc_name" = "java" ]; then
          if [ "$_tomcat_checked" -eq 0 ]; then
            # Solo escanear ps si hay un listener java; antes se hacia en cada corrida.
            _tomcat_checked=1
            TOMCAT_HOME=$(ps -eo args 2>/dev/null | sed -n 's/.*Dcatalina\.\(home\|base\)=\([^ ]*\).*/\2/p' | head -n1)
            CATALINA_JAR=""
            if [ -n "$TOMCAT_HOME" ] && [ -d "$TOMCAT_HOME" ] && [ -f "$TOMCAT_HOME/lib/catalina.jar" ]; then
              CATALINA_JAR="$TOMCAT_HOME/lib/catalina.jar"
            fi
            export TOMCAT_HOME CATALINA_JAR
          fi
          if [ -n "$TOMCAT_HOME" ] || command -v tomcat >/dev/null 2>&1; then
            _final_name="Tomcat"
          fi
        fi
        if [ "$svc_name" = "master" ]; then
          _final_name="Postfix"
        fi
        printf '%s:%s\n' "$_final_name" "$svc_ports" >>"$STATS_TMPDIR/services_new"

        _svc_idx=$((_svc_idx + 1))
        (
          svc_ver=$(get_service_version "$svc_name")
          if [ -n "$svc_ver" ] && [ "$svc_ver" != "N/A" ]; then
            printf '%s:%s\n' "$_final_name" "$svc_ver" >"$STATS_TMPDIR/sv.$_svc_idx"
          fi
        ) &
      done <"$STATS_TMPDIR/services"
      wait
      cat "$STATS_TMPDIR"/sv.* 2>/dev/null >>"$STATS_TMPDIR/service_versions"
      mv "$STATS_TMPDIR/services_new" "$STATS_TMPDIR/services"
    fi
  } &
  (df -P -h 2>/dev/null | awk 'NR>1 && $0 !~ /tmpfs|none|udev|shm|loop|efivarfs|overlay|nsfs/ {gsub(/%/,"",$5); print $6":"$5":"$2":"$4}' >"$STATS_TMPDIR/discos") &
  (ps -eo comm,pcpu,pmem 2>/dev/null | tail -n +2 >"$STATS_TMPDIR/psraw";
   sort -k3 -nr "$STATS_TMPDIR/psraw" 2>/dev/null | awk 'NR<=3 {printf "%s%s", sep, $1; sep=", "}' >"$STATS_TMPDIR/ram";
   sort -k2 -nr "$STATS_TMPDIR/psraw" 2>/dev/null | awk 'NR<=3 {printf "%s%s", sep, $1; sep=", "}' >"$STATS_TMPDIR/cpu_top") &

  sleep 0.3
  CPU_2=$(head -n1 /proc/stat)
  wait
  SERVICES=$(cat "$STATS_TMPDIR/services" 2>/dev/null)
  SERVICE_VERSIONS=$(sort -u "$STATS_TMPDIR/service_versions" 2>/dev/null)
  TOP_RAM_LIST=$(cat "$STATS_TMPDIR/ram" 2>/dev/null)
  TOP_CPU_LIST=$(cat "$STATS_TMPDIR/cpu_top" 2>/dev/null)
  DISCOS_DATA=$(cat "$STATS_TMPDIR/discos" 2>/dev/null)

  if [ "$FAST" -eq 1 ]; then
    FAILED_SERVICES_LIST=""
    FAILED_SERVICES_COUNT=0
  elif command -v systemctl >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
      FAILED_SERVICES_LIST=$(timeout 3 systemctl list-units --failed --type=service --no-legend --no-pager 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i~/\.service/) print $i}')
    else
      FAILED_SERVICES_LIST=$(systemctl list-units --failed --type=service --no-legend --no-pager 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i~/\.service/) print $i}')
    fi
    FAILED_SERVICES_COUNT=$(printf '%s' "$FAILED_SERVICES_LIST" | awk 'NF{c++} END{print c+0}')
  elif command -v rc-status >/dev/null 2>&1; then
    FAILED_SERVICES_LIST=$(rc-status --crashed 2>/dev/null | awk '{print $1}')
    FAILED_SERVICES_COUNT=$(printf '%s' "$FAILED_SERVICES_LIST" | awk 'NF{c++} END{print c+0}')
  else
    FAILED_SERVICES_LIST=""
    FAILED_SERVICES_COUNT=0
  fi

  read -r CPU_USAGE_PERC IOWAIT_PERC <<<"$(printf "%s\n%s" "$CPU_1" "$CPU_2" | awk '{
      t=0; for(j=2;j<=NF;j++) t+=$j; u[NR]=t; idl[NR]=$5; wai[NR]=$6;
  } END {
      diff_t=u[2]-u[1]; 
      diff_i=(idl[2]+wai[2])-(idl[1]+wai[1]);
      diff_w=wai[2]-wai[1];
      if(diff_t>0) { 
          usage=100*(diff_t-diff_i)/diff_t; 
          iowait=100*diff_w/diff_t;
          if(usage<0) usage=0; if(usage>100) usage=100; 
          if(iowait<0) iowait=0; if(iowait>100) iowait=100;
          printf "%.1f %.1f", usage, iowait; 
      } else print "0 0";
  }')"
}

draw_line() {
  local text="$1"
  local target_visible=$((WIDTH - 4))
  local cont_indent="  "
  local first=1
  local cur="$text"
  local guard=0
  while :; do
    guard=$((guard + 1))
    [ "$guard" -gt 20 ] && break
    local avail=$target_visible
    local prefix=""
    if [ "$first" -eq 0 ]; then
      prefix="$cont_indent"
      avail=$((target_visible - 2))
      [ "$avail" -lt 20 ] && avail=20
    fi
    local len
    vis_len "$cur"
    len=$VIS_LEN
    if [ "$len" -le "$avail" ]; then
      local out="${prefix}${cur}"
      local padding=$((target_visible - len - ${#prefix}))
      [ "$padding" -lt 0 ] && padding=0
      local spacer
      printf -v spacer '%*s' "$padding" ''
      echo -e "│ $out$spacer │"
      break
    fi
    local raw_len=${#cur}
    local i=0 vis=0
    local last_space_raw=-1
    local cut_raw=0
    while [ "$i" -lt "$raw_len" ]; do
      local rest="${cur:$i}"
      case "$rest" in
        $'\e['*)
          local seq="${rest%%m*}"
          if [ "$seq" != "$rest" ]; then
            i=$((i + ${#seq} + 1))
            continue
          fi
          ;;
      esac
      case "$rest" in
        '\033['* | '\e['*)
          local seq2="${rest%%m*}"
          if [ "$seq2" != "$rest" ]; then
            i=$((i + ${#seq2} + 1))
            continue
          fi
          ;;
      esac
      local ch="${cur:$i:1}"
      if [ "$ch" = " " ]; then
        last_space_raw=$i
      fi
      vis=$((vis + 1))
      i=$((i + 1))
      if [ "$vis" -ge "$avail" ]; then
        while [ "$i" -lt "$raw_len" ]; do
          local r2="${cur:$i}"
          case "$r2" in
            $'\e['*)
              local s2="${r2%%m*}"
              [ "$s2" = "$r2" ] && break
              i=$((i + ${#s2} + 1))
              continue
              ;;
          esac
          case "$r2" in
            '\033['* | '\e['*)
              local s3="${r2%%m*}"
              [ "$s3" = "$r2" ] && break
              i=$((i + ${#s3} + 1))
              continue
              ;;
          esac
          break
        done
        cut_raw=$i
        break
      fi
    done
    [ "$cut_raw" -gt 0 ] && cut_raw=$(char_start "$cur" "$cut_raw")
    [ "$cut_raw" -eq 0 ] && cut_raw=$raw_len
    local chunk rest_text
    local use_space=0
    if [ "$last_space_raw" -gt 0 ] && [ "$last_space_raw" -lt "$cut_raw" ]; then
      local tail_seg="${cur:$((last_space_raw + 1)):$((cut_raw - last_space_raw - 1))}"
      local tail_clean
      strip_ansi "$tail_seg"
      tail_clean=$STRIPPED
      case "$tail_clean" in
        *" "*)
          use_space=1
          ;;
        *)
          local word_seg="${cur:$((last_space_raw + 1))}"
          local word_clean
          strip_ansi "$word_seg"
          word_clean=$STRIPPED
          word_clean="${word_clean%% *}"
          local cont_avail=$((target_visible - 2))
          if [ "${#word_clean}" -le "$cont_avail" ]; then
            use_space=1
          else
            use_space=0
          fi
          ;;
      esac
    fi
    if [ "$use_space" -eq 1 ]; then
      chunk="${cur:0:$last_space_raw}"
      rest_text="${cur:$((last_space_raw + 1))}"
    else
      chunk="${cur:0:$cut_raw}"
      rest_text="${cur:$cut_raw}"
    fi
    if [ -z "$chunk" ]; then
      break
    fi
    local last_code=""
    last_code=$(printf '%s' "$chunk" | grep -o '\\033\[[0-9;]*m\|\\e\[[0-9;]*m' 2>/dev/null | tail -n 1)
    if [ -n "$last_code" ] && [ "$last_code" != '\033[0m' ] && [ "$last_code" != '\e[0m' ]; then
      chunk="${chunk}${NC}"
      rest_text="${last_code}${rest_text}"
    fi
    local len_c
    vis_len "$chunk"
    len_c=$VIS_LEN
    local out_c="${prefix}${chunk}"
    local pad_c=$((target_visible - len_c - ${#prefix}))
    [ "$pad_c" -lt 0 ] && pad_c=0
    local sp_c
    printf -v sp_c '%*s' "$pad_c" ''
    echo -e "│ $out_c$sp_c │"
    cur="$rest_text"
    first=0
    [ -z "$cur" ] && break
  done
}

draw_bar() {
  local percent=${1:-0}
  if ! [[ "$percent" =~ ^[0-9]+$ ]]; then
    percent=0
  fi
  local bar_size=15
  local filled=$((percent * bar_size / 100))
  [ "$filled" -gt "$bar_size" ] && filled=$bar_size
  local empty=$((bar_size - filled))
  local color=$VERDE
  [ "$percent" -gt 70 ] && color=$AZUL
  [ "$percent" -gt 90 ] && color=$ROJO

  local bar_filled="" bar_empty=""
  if [ "$filled" -gt 0 ]; then
    printf -v bar_filled '%*s' "$filled" ''
    bar_filled=${bar_filled// /█}
  fi
  if [ "$empty" -gt 0 ]; then
    printf -v bar_empty '%*s' "$empty" ''
    bar_empty=${bar_empty// /░}
  fi
  printf "[%s%s%s] %3d%%" "${color}${bar_filled}" "${BLANCO}${bar_empty}" "${NC}" "$percent"
}

get_distro_ver() {
  [ -n "${DISTRO_NAME:-}" ] && return 0
  DISTRO_NAME=$(grep '^NAME=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
  [ -z "$DISTRO_NAME" ] && DISTRO_NAME=$(awk '{print $1}' /etc/redhat-release 2>/dev/null || echo "Unknown")
  DISTRO_VER=$(grep '^VERSION=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"' | awk '{print $1}')
  [ -z "$DISTRO_VER" ] && DISTRO_VER=$(grep '^VERSION_ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
  [ -z "$DISTRO_VER" ] && DISTRO_VER=$(grep '^BUILD_ID=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')
  [ -z "$DISTRO_VER" ] && DISTRO_VER=$(grep -oE '[0-9]+\.[0-9]+' /etc/redhat-release 2>/dev/null | head -n1 || echo "Rolling")
  [ -z "$DISTRO_VER" ] && DISTRO_VER="Rolling"
}

pad_label() {  local text="$1"
  local width="$2"
  local len
  vis_len "$text"
  len=$VIS_LEN

  local pad=$((width - len))
  [ "$pad" -lt 0 ] && pad=0
  local spacer
  printf -v spacer '%*s' "$pad" ''
  echo -n "$text$spacer"
}

render_dashboard() {
  [ -t 1 ] && tput civis 2>/dev/null || true
  local H_LINE
  printf -v H_LINE '%*s' "$((WIDTH - 2))" ''
  H_LINE=${H_LINE// /─}
  echo -e "┌${H_LINE}┐"
  draw_line "${BOLD}[$L_T_SISTEMA]${NC}"
  draw_line "Hostname: ${VERDE}$HOSTNAME${NC}"
  draw_line "OS: ${AZUL}$OS${NC} ($VERSION)"
  draw_line "$L_INST $FECINS ($ANTIGUEDAD) | Boot: ${AZUL}$LAST_REBOOT${NC}"
  draw_line "Uptime: ${AZUL}$UPTIME${NC}"
  echo -e "├${H_LINE}┤"
  draw_line "${BOLD}[HARDWARE]${NC}"
  draw_line "CPU: $PROC @ $MHZ $L_MHZ"
  draw_line "$(pad_label "$L_CPU_USE" 25) $(draw_bar ${CPU_USAGE_PERC%.*}) | Cores: ${AZUL}$CORES${NC}"
  local LOAD_PERC=$(awk -v l="$LOAD" -v c="$CORES" "BEGIN { p=(l*100)/c; if(p>100) p=100; print int(p) }")
  draw_line "$(pad_label "${L_LOAD_PRE}$LOAD)" 25) $(draw_bar $LOAD_PERC) | Procs: ${AZUL}$PS_COUNT${NC}"
  draw_line "$(pad_label "$L_MEM" 25) $(draw_bar $MEM_PERC) | T: ${MEMTOTAL}Mb $L_FREE ${MEMFREE}Mb"
  draw_line "$(pad_label "$L_IOWAIT" 25) $(draw_bar ${IOWAIT_PERC%.*})"
  draw_line "$L_USERS ${AZUL}$USERS${NC}"
  echo -e "├${H_LINE}┤"
  draw_line "${BOLD}[$L_T_ESTADO]${NC}"
  local S_COLOR=$VERDE
  [ "$FAILED_SERVICES_COUNT" -gt 0 ] && S_COLOR=$ROJO
  draw_line "$L_FAILED ${S_COLOR}$FAILED_SERVICES_COUNT${NC}"
  if [ "$FAILED_SERVICES_COUNT" -gt 0 ]; then
    while read -r s; do [ -n "$s" ] && draw_line "  - ${ROJO}$s${NC}"; done <<<"$FAILED_SERVICES_LIST"
  fi
  draw_line "Top RAM: ${AZUL}$TOP_RAM_LIST${NC}"
  draw_line "Top CPU: ${AZUL}$TOP_CPU_LIST${NC}"
  if [ -n "$IFACE" ]; then
    echo -e "├${H_LINE}┤"
    draw_line "${BOLD}[$L_T_RED]${NC}"
    if [ -n "$IP" ]; then
      draw_line "$L_IFACE ${AZUL}$IFACE${NC} @ ${AZUL}$IP${NC}"
    else
      draw_line "$L_IFACE ${AZUL}$IFACE${NC}"
    fi
    draw_line "$L_RX ${VERDE}$RX_HUMAN${NC} | $L_TX ${VERDE}$TX_HUMAN${NC}"
    draw_line "$L_CONN ${AZUL}$CONEXIONES${NC} | $L_ERRORS ${ROJO}RX: $RX_ERRS / TX: $TX_ERRS${NC}"
  fi
  echo -e "├${H_LINE}┤"
  draw_line "${BOLD}[$L_T_ALMAC]${NC}"
  while read -r d; do
    [ -z "$d" ] && continue
    IFS=: read -r mount perc total free <<<"$d"
    vis_len "$mount"
    if [ "$VIS_LEN" -gt 25 ]; then
      local _mh _mt
      _mh=$(char_start "$mount" 11)
      _mt=$(char_start "$mount" $((${#mount} - 11)))
      mount="${mount:0:$_mh}...${mount:$_mt}"
    fi
    draw_line "$(pad_label "$mount" 25) $(draw_bar "$perc") | T: ${total} $L_FREE ${free}"
  done <<<"$DISCOS_DATA"
  echo -e "├${H_LINE}┤"
  draw_line "${BOLD}[$L_T_SERV]${NC}"
  local svc_indent=2
  local svc_name_col=22
  local svc_cont_pad
  printf -v svc_cont_pad '%*s' "$((svc_indent + svc_name_col))" ''
  while read -r s; do
    [ -z "$s" ] && continue
    IFS=: read -r name ports <<<"$s"
    local name_vis_len
    vis_len "$name"
    name_vis_len=$VIS_LEN
    local padding_count=$((svc_name_col - name_vis_len))
    # nombre mas largo que la columna: al menos 1 espacio, nunca pegar nombre y puertos
    [ "$padding_count" -lt 1 ] && padding_count=1
    local name_colored="${VERDE}$name${NC}"
    local padding_spaces
    printf -v padding_spaces '%*s' "$padding_count" ''
    local prefix="  $name_colored$padding_spaces"
    local prefix_vis=$((svc_indent + name_vis_len + padding_count))

    local current_line="$prefix"
    local current_vis=$prefix_vis
    IFS=',' read -ra ADDR <<<"$ports"
    local addr_total=${#ADDR[@]}
    local ports_display=()
    local _pi=0
    while [ "$_pi" -lt "$addr_total" ] && [ "$_pi" -lt "$MAX_SVC_PORTS" ]; do
      ports_display+=("${ADDR[$_pi]}")
      _pi=$((_pi + 1))
    done
    if [ "$addr_total" -gt "$MAX_SVC_PORTS" ]; then
      ports_display+=("+$((addr_total - MAX_SVC_PORTS)) $L_MORE")
    fi
    for port in "${ports_display[@]}"; do
      local port_trimmed="${port#"${port%%[![:space:]]*}"}"
      port_trimmed="${port_trimmed%"${port_trimmed##*[![:space:]]}"}"
      local add_len
      if [[ "$current_line" == "$prefix" ]] || [[ "$current_line" =~ ^[[:space:]]+$ ]]; then
        add_len=${#port_trimmed}
      else
        add_len=$((${#port_trimmed} + 2))
      fi
      if [ $((current_vis + add_len)) -gt $((WIDTH - 4)) ]; then
        draw_line "$current_line"
        current_line="${svc_cont_pad}${port_trimmed}"
        current_vis=$((svc_indent + svc_name_col + ${#port_trimmed}))
      elif [[ "$current_line" == "$prefix" ]] || [[ "$current_line" =~ ^[[:space:]]+$ ]]; then
        current_line+="$port_trimmed"
        current_vis=$((current_vis + ${#port_trimmed}))
      else
        current_line+=", $port_trimmed"
        current_vis=$((current_vis + ${#port_trimmed} + 2))
      fi
    done
    [ -n "$current_line" ] && draw_line "$current_line"
  done <<<"$SERVICES"

  echo -e "├${H_LINE}┤"
  draw_line "${BOLD}[$L_T_VER]${NC}"
  get_distro_ver
  local d_name="$DISTRO_NAME"
  local d_ver="$DISTRO_VER"

  local ver_output="$d_name:$d_ver"
  if [ -n "$SERVICE_VERSIONS" ]; then
    while read -r sv; do
      [ -n "$sv" ] && ver_output+=",$sv"
    done <<<"$SERVICE_VERSIONS"
  fi

  local current_ver_line="  "
  local current_ver_vis=2
  IFS=',' read -ra V_ADDR <<<"$ver_output"
  for v_pair in "${V_ADDR[@]}"; do
    [ -z "$v_pair" ] && continue
    local v_name="${v_pair%%:*}"
    local v_val="${v_pair#*:}"

    local v_str="${VERDE}$v_name${NC}:${BLANCO}$v_val${NC}"
    local v_name_len v_val_len
    vis_len "$v_name"
    v_name_len=$VIS_LEN
    vis_len "$v_val"
    v_val_len=$VIS_LEN
    local v_len=$((v_name_len + v_val_len + 1))

    if [ "$current_ver_line" = "  " ]; then
      current_ver_line+="$v_str"
      current_ver_vis=$((current_ver_vis + v_len))
    elif [ $((current_ver_vis + v_len + 2)) -gt $((WIDTH - 4)) ]; then
      draw_line "$current_ver_line"
      current_ver_line="  $v_str"
      current_ver_vis=$((2 + v_len))
    else
      current_ver_line+="${BLANCO}, ${NC}$v_str"
      current_ver_vis=$((current_ver_vis + v_len + 2))
    fi
  done
  [ -n "$current_ver_line" ] && draw_line "$current_ver_line"

  echo -e "└${H_LINE}┘"

  while read -r d; do
    [ -z "$d" ] && continue
    IFS=: read -r mount perc _rest <<<"$d"
    if [[ "$perc" =~ ^[0-9]+$ ]] && [ "$perc" -gt 90 ]; then
      echo -e "  ${ROJO}${BOLD}WARNING:${NC} FS $mount $L_W_FS_MID $perc% $L_W_FS_END"
    fi
  done <<<"$DISCOS_DATA"
  if [ -n "$LOAD" ] && awk -v v_load="$LOAD" -v cores="$CORES" 'BEGIN {exit !(v_load >= cores && v_load >= 1.0)}' 2>/dev/null; then
    echo -e "  ${ROJO}${BOLD}WARNING:${NC} High LOAD: $LOAD"
  fi
  [ "$PS_COUNT" -gt "$LIMITE_PROC" ] && echo -e "  ${ROJO}${BOLD}WARNING:${NC} $L_W_PROC $PS_COUNT ($L_W_LIM $LIMITE_PROC)"
  [ "$CONEXIONES" -gt "$LIMITE_CONX" ] && echo -e "  ${ROJO}${BOLD}WARNING:${NC} $L_W_CONN $CONEXIONES ($L_W_LIM $LIMITE_CONX)"
}

output_ansible() {
  echo "HOSTNAME: $HOSTNAME"
  echo "OS: $OS"
  echo "VERSION: $VERSION"
  echo "UPTIME: $UPTIME"
  echo "INSTALL_DATE: $FECINS"
  echo "INSTALL_AGE: $ANTIGUEDAD"
  echo "LOAD: ${LOAD:-0}"
  echo "CPU_USAGE: ${CPU_USAGE_PERC:-0}%"
  echo "IOWAIT: ${IOWAIT_PERC:-0}%"
  echo "MEM_USAGE: ${MEM_PERC:-0}%"
  echo "MEM_TOTAL_MB: ${MEMTOTAL:-0}"
  echo "MEM_FREE_MB: ${MEMFREE_RAW:-0}"
  echo "MEM_AVAILABLE_MB: ${MEMFREE:-0}"
  echo "FAILED_SERVICES: ${FAILED_SERVICES_COUNT:-0}"
  echo "CONNECTIONS: ${CONEXIONES:-0}"
  echo "RX_ERRORS: ${RX_ERRS:-0}"
  echo "TX_ERRORS: ${TX_ERRS:-0}"
  echo "DISK_ALERTS: $(printf '%s' "$DISCOS_DATA" | awk -F: '$2>90{count++} END{print count+0}')"
}

json_num() {
  local v="${1:-0}"
  if [[ "$v" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then printf '%s' "$v"; else printf '0'; fi
}

json_escape() {
  # Sin sed: un proceso por campo era caro y no escapaba saltos de linea reales.
  local s="${1-}"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  s=${s//$'\n'/\\n}
  s=${s//$'\b'/\\b}
  s=${s//$'\f'/\\f}
  s=${s//$'\v'/\\u000b}
  printf '%s' "$s"
}

output_json() {
  get_distro_ver
  local _mhz _cores _usage _iowait _load
  _mhz=$(json_num "$MHZ"); _cores=$(json_num "$CORES")
  _usage=$(json_num "$CPU_USAGE_PERC"); _iowait=$(json_num "$IOWAIT_PERC"); _load=$(json_num "$LOAD")
  local _mt _mu _mf _mp _mfr
  _mt=$(json_num "$MEMTOTAL"); _mu=$(json_num "$MEMUSED"); _mf=$(json_num "$MEMFREE"); _mp=$(json_num "$MEM_PERC")
  _mfr=$(json_num "$MEMFREE_RAW")
  local _rxb _txb _rxe _txe _con _fail _procs _users
  _rxb=$(json_num "$RX_BYTES"); _txb=$(json_num "$TX_BYTES")
  _rxe=$(json_num "$RX_ERRS"); _txe=$(json_num "$TX_ERRS"); _con=$(json_num "$CONEXIONES")
  _fail=$(json_num "$FAILED_SERVICES_COUNT"); _procs=$(json_num "$PS_COUNT"); _users=$(json_num "$USERS")

  local _disks_json=""
  while IFS=: read -r _m _p _t _f; do
    [ -z "$_m" ] && continue
    [ -n "$_disks_json" ] && _disks_json+=", "
    _disks_json+="{\"mount\": \"$(json_escape "$_m")\", \"use_pct\": $(json_num "$_p"), \"total\": \"$(json_escape "$_t")\", \"free\": \"$(json_escape "$_f")\"}"
  done <<<"$DISCOS_DATA"

  local _svc_json="" _ver_json=""
  while IFS=: read -r _n _pt; do
    [ -z "$_n" ] && continue
    [ -n "$_svc_json" ] && _svc_json+=", "
    _svc_json+="\"$(json_escape "$_n")\": \"$(json_escape "$_pt")\""
  done <<<"$SERVICES"
  if [ -n "$SERVICE_VERSIONS" ]; then
    while IFS=: read -r _n _v; do
      [ -z "$_n" ] && continue
      [ -n "$_ver_json" ] && _ver_json+=", "
      _ver_json+="\"$(json_escape "$_n")\": \"$(json_escape "$_v")\""
    done <<<"$SERVICE_VERSIONS"
  fi
  if [ -n "$_ver_json" ]; then
    _ver_json="\"$(json_escape "$DISTRO_NAME")\": \"$(json_escape "$DISTRO_VER")\", $_ver_json"
  else
    _ver_json="\"$(json_escape "$DISTRO_NAME")\": \"$(json_escape "$DISTRO_VER")\""
  fi

  cat <<EOF
{
  "hostname": "$(json_escape "$HOSTNAME")",
  "os": "$(json_escape "$OS")",
  "version": "$(json_escape "$VERSION")",
  "uptime": "$(json_escape "$UPTIME")",
  "install_date": "$(json_escape "$FECINS")",
  "install_age": "$(json_escape "$ANTIGUEDAD")",
  "distro": {"name": "$(json_escape "$DISTRO_NAME")", "version": "$(json_escape "$DISTRO_VER")"},
  "cpu": {
    "model": "$(json_escape "$PROC")",
    "mhz": $_mhz,
    "cores": $_cores,
    "usage": $_usage,
    "iowait": $_iowait,
    "load": $_load
  },
  "memory": {
    "total_mb": $_mt,
    "used_mb": $_mu,
    "free_mb": $_mfr,
    "available_mb": $_mf,
    "usage_pct": $_mp
  },
  "network": {
    "interface": "$(json_escape "$IFACE")",
    "ip": "$(json_escape "$IP")",
    "rx_bytes": $_rxb,
    "tx_bytes": $_txb,
    "rx_errors": $_rxe,
    "tx_errors": $_txe,
    "connections": $_con
  },
  "disks": [$_disks_json],
  "services": {$_svc_json},
  "service_versions": {$_ver_json},
  "health": {
    "failed_services": $_fail,
    "processes": $_procs,
    "users": $_users
  }
}
EOF
}

collect_data
if [ "$JSON" -eq 1 ]; then output_json; elif [ "$ANSIBLE" -eq 1 ]; then output_ansible; else render_dashboard; echo " "; fi
