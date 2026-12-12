#!/usr/bin/env bash
# =============================================================================
# AstraBash Module: table — Advanced tabular data rendering
# =============================================================================
[[ -n "${_AB_MOD_TABLE_LOADED:-}" ]] && return 0
_AB_MOD_TABLE_LOADED=1

# ---------------------------------------------------------------------------
# Internal state (declare -gA to survive autoload function scope)
# ---------------------------------------------------------------------------
declare -gA _AB_TBL_HEADERS=()
declare -gA _AB_TBL_ROWS=()
declare -gA _AB_TBL_ROW_COUNT=()
declare -gA _AB_TBL_COL_COUNT=()
declare -gA _AB_TBL_STYLE=()
declare -gA _AB_TBL_ALIGN=()
declare -gA _AB_TBL_SORT_COL=()
declare -gA _AB_TBL_SORT_DIR=()

readonly _AB_TBL_DEFAULT_STYLE="grid"

_ab_tbl_bold() { printf '\033[1m%s\033[0m' "$*"; }

# ---------------------------------------------------------------------------
# ab::table::new NAME — create a named table (NAME required)
# ---------------------------------------------------------------------------
ab::table::new() {
  local id="$1"
  [[ -z "${id}" ]] && {
    printf '[table::new] NAME is required\n' >&2
    return 1
  }
  _AB_TBL_HEADERS["${id}"]=""
  _AB_TBL_ROWS["${id}"]=""
  _AB_TBL_ROW_COUNT["${id}"]=0
  _AB_TBL_COL_COUNT["${id}"]=0
  _AB_TBL_STYLE["${id}"]="${_AB_TBL_DEFAULT_STYLE}"
  _AB_TBL_ALIGN["${id}"]=""
  _AB_TBL_SORT_COL["${id}"]="-1"
  _AB_TBL_SORT_DIR["${id}"]="asc"
}

# ---------------------------------------------------------------------------
# ab::table::add_header NAME COL...
# ---------------------------------------------------------------------------
ab::table::add_header() {
  local id="$1"
  shift
  local headers=""
  local col
  for col in "$@"; do
    col="${col//$'\x01'/_}"
    headers+="${col}"$'\x01'
  done
  _AB_TBL_HEADERS["${id}"]="${headers%$'\x01'}"
  _AB_TBL_COL_COUNT["${id}"]=$#
}

# ---------------------------------------------------------------------------
# ab::table::add_row NAME CELL...
# ---------------------------------------------------------------------------
ab::table::add_row() {
  local id="$1"
  shift
  local row="" cell
  for cell in "$@"; do
    cell="${cell//$'\x01'/_}"
    cell="${cell//$'\x02'/_}"
    row+="${cell}"$'\x01'
  done
  row="${row%$'\x01'}"
  local current="${_AB_TBL_ROWS["${id}"]:-}"
  if [[ -z "${current}" ]]; then
    _AB_TBL_ROWS["${id}"]="${row}"
  else
    _AB_TBL_ROWS["${id}"]="${current}"$'\x02'"${row}"
  fi
  _AB_TBL_ROW_COUNT["${id}"]=$((${_AB_TBL_ROW_COUNT["${id}"]:-0} + 1))
}

# ---------------------------------------------------------------------------
# ab::table::set_style NAME STYLE
# ---------------------------------------------------------------------------
ab::table::set_style() {
  _AB_TBL_STYLE["$1"]="${2:-grid}"
}

# ---------------------------------------------------------------------------
# ab::table::set_align NAME COL_IDX ALIGN  (left|right|center)
# ---------------------------------------------------------------------------
ab::table::set_align() {
  local id="$1" col="$2" align="${3:-left}"
  local current="${_AB_TBL_ALIGN["${id}"]:-}"
  _AB_TBL_ALIGN["${id}"]="${current}${col}:${align},"
}

# ---------------------------------------------------------------------------
# ab::table::sort_by NAME COL_IDX [asc|desc]
# ---------------------------------------------------------------------------
ab::table::sort_by() {
  _AB_TBL_SORT_COL["$1"]="${2:-0}"
  _AB_TBL_SORT_DIR["$1"]="${3:-asc}"
}

# ---------------------------------------------------------------------------
# ab::table::count NAME
# ---------------------------------------------------------------------------
ab::table::count() {
  printf '%d' "${_AB_TBL_ROW_COUNT["${1}"]:-0}"
}

# ---------------------------------------------------------------------------
# Internal: compute per-column max widths into _AB_TBL_W_<id>_<col>
# ---------------------------------------------------------------------------
_ab_tbl_col_widths() {
  local id="$1"
  local headers="${_AB_TBL_HEADERS["${id}"]:-}"
  local rows_raw="${_AB_TBL_ROWS["${id}"]:-}"
  local ncols="${_AB_TBL_COL_COUNT["${id}"]:-0}"

  declare -gA _AB_TBL_WIDTHS_TMP=()
  local i
  if [[ -n "${headers}" ]]; then
    IFS=$'\x01' read -ra _hdr_arr <<<"${headers}"
    for i in "${!_hdr_arr[@]}"; do
      local len="${#_hdr_arr[$i]}"
      local cur="${_AB_TBL_WIDTHS_TMP["${i}"]:-0}"
      if ((len > cur)); then
        _AB_TBL_WIDTHS_TMP["${i}"]="${len}"
      fi
    done
  fi

  if [[ -n "${rows_raw}" ]]; then
    local row
    while IFS= read -r row; do
      IFS=$'\x01' read -ra _cell_arr <<<"${row}"
      for i in "${!_cell_arr[@]}"; do
        local len="${#_cell_arr[$i]}"
        local cur="${_AB_TBL_WIDTHS_TMP["${i}"]:-0}"
        if ((len > cur)); then
          _AB_TBL_WIDTHS_TMP["${i}"]="${len}"
        fi
      done
    done < <(printf '%s' "${rows_raw}" | tr $'\x02' '\n')
  fi
}

# ---------------------------------------------------------------------------
# Internal: pad a cell value
# ---------------------------------------------------------------------------
_ab_tbl_pad() {
  local val="$1" width="$2" align="${3:-left}"
  local vlen="${#val}"
  local pad=$((width - vlen))
  if ((pad < 0)); then
    pad=0
  fi
  case "${align}" in
    right) printf '%*s%s' "${pad}" '' "${val}" ;;
    center)
      local lpad=$((pad / 2))
      local rpad=$((pad - lpad))
      printf '%*s%s%*s' "${lpad}" '' "${val}" "${rpad}" ''
      ;;
    *) printf '%s%*s' "${val}" "${pad}" '' ;;
  esac
}

# ---------------------------------------------------------------------------
# Internal: get alignment for a column
# ---------------------------------------------------------------------------
_ab_tbl_get_align() {
  local id="$1" col="$2"
  local aligns="${_AB_TBL_ALIGN["${id}"]:-}"
  if [[ "${aligns}" =~ ${col}:([a-z]+) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  else
    printf 'left'
  fi
}

# ---------------------------------------------------------------------------
# Internal: sort rows in-place
# ---------------------------------------------------------------------------
_ab_tbl_sort_rows() {
  local id="$1"
  local col="${_AB_TBL_SORT_COL["${id}"]:-"-1"}"
  local dir="${_AB_TBL_SORT_DIR["${id}"]:-asc}"
  local rows_raw="${_AB_TBL_ROWS["${id}"]:-}"
  [[ "${col}" == "-1" || -z "${rows_raw}" ]] && return 0

  local sorted
  if [[ "${dir}" == "desc" ]]; then
    sorted="$(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n' | grep -v '^$' |
      awk -F$'\x01' -v c="$((col + 1))" '{print $c "\x03" $0}' |
      sort -t$'\x03' -k1,1r | cut -d$'\x03' -f2 | tr '\n' $'\x02')"
  else
    sorted="$(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n' | grep -v '^$' |
      awk -F$'\x01' -v c="$((col + 1))" '{print $c "\x03" $0}' |
      sort -t$'\x03' -k1,1 | cut -d$'\x03' -f2 | tr '\n' $'\x02')"
  fi
  _AB_TBL_ROWS["${id}"]="${sorted%$'\x02'}"
}

# ---------------------------------------------------------------------------
# ab::table::filter NAME COL_IDX PATTERN
# ---------------------------------------------------------------------------
ab::table::filter() {
  local id="$1" col="$2" pattern="$3"
  local rows_raw="${_AB_TBL_ROWS["${id}"]:-}"
  [[ -z "${rows_raw}" ]] && return 0

  local filtered="" count=0
  local row
  while IFS= read -r row; do
    [[ -z "${row}" ]] && continue
    IFS=$'\x01' read -ra cells <<<"${row}"
    local val="${cells[${col}]:-}"
    if [[ "${val}" =~ ${pattern} ]]; then
      if [[ -z "${filtered}" ]]; then
        filtered="${row}"
      else
        filtered+=$'\x02'"${row}"
      fi
      count=$((count + 1))
    fi
  done < <(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n')

  _AB_TBL_ROWS["${id}"]="${filtered}"
  _AB_TBL_ROW_COUNT["${id}"]="${count}"
}

# ---------------------------------------------------------------------------
# ab::table::render NAME — print formatted table to stdout
# ---------------------------------------------------------------------------
ab::table::render() {
  local id="$1"
  local style="${_AB_TBL_STYLE["${id}"]:-grid}"

  _ab_tbl_sort_rows "${id}"
  _ab_tbl_col_widths "${id}"

  local headers="${_AB_TBL_HEADERS["${id}"]:-}"
  local rows_raw="${_AB_TBL_ROWS["${id}"]:-}"
  local ncols="${_AB_TBL_COL_COUNT["${id}"]:-0}"

  local sep="+"
  local i
  for ((i = 0; i < ncols; i++)); do
    local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
    local dashes
    dashes="$(printf '%*s' "$((w + 2))" '' | tr ' ' '-')"
    sep+="${dashes}+"
  done

  local hsep="+"
  for ((i = 0; i < ncols; i++)); do
    local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
    local dashes
    dashes="$(printf '%*s' "$((w + 2))" '' | tr ' ' '=')"
    hsep+="${dashes}+"
  done

  case "${style}" in
    grid | rounded)
      printf '%s\n' "${sep}"
      if [[ -n "${headers}" ]]; then
        IFS=$'\x01' read -ra hdr_arr <<<"${headers}"
        local hline="|"
        for i in "${!hdr_arr[@]}"; do
          local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
          local align
          align="$(_ab_tbl_get_align "${id}" "${i}")"
          local cell
          cell="$(_ab_tbl_pad "${hdr_arr[$i]}" "${w}" "${align}")"
          hline+=" $(_ab_tbl_bold "${cell}") |"
        done
        printf '%s\n' "${hline}"
        printf '%s\n' "${hsep}"
      fi
      if [[ -n "${rows_raw}" ]]; then
        local row
        while IFS= read -r row; do
          IFS=$'\x01' read -ra cells <<<"${row}"
          local rline="|"
          for i in "${!cells[@]}"; do
            local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
            local align
            align="$(_ab_tbl_get_align "${id}" "${i}")"
            local cell
            cell="$(_ab_tbl_pad "${cells[$i]}" "${w}" "${align}")"
            rline+=" ${cell} |"
          done
          printf '%s\n' "${rline}"
          printf '%s\n' "${sep}"
        done < <(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n' | grep -v '^$')
      fi
      ;;

    simple)
      if [[ -n "${headers}" ]]; then
        IFS=$'\x01' read -ra hdr_arr <<<"${headers}"
        local hline=""
        for i in "${!hdr_arr[@]}"; do
          local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
          hline+="$(_ab_tbl_pad "${hdr_arr[$i]}" "${w}" "left")  "
        done
        printf '%s\n' "${hline}"
        printf '%s\n' "${sep/+/-}"
      fi
      if [[ -n "${rows_raw}" ]]; then
        local row
        while IFS= read -r row; do
          IFS=$'\x01' read -ra cells <<<"${row}"
          local rline=""
          for i in "${!cells[@]}"; do
            local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
            local align
            align="$(_ab_tbl_get_align "${id}" "${i}")"
            rline+="$(_ab_tbl_pad "${cells[$i]}" "${w}" "${align}")  "
          done
          printf '%s\n' "${rline}"
        done < <(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n' | grep -v '^$')
      fi
      ;;

    minimal)
      if [[ -n "${headers}" ]]; then
        IFS=$'\x01' read -ra hdr_arr <<<"${headers}"
        for i in "${!hdr_arr[@]}"; do
          if ((i > 0)); then
            printf '  '
          fi
          local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
          _ab_tbl_pad "${hdr_arr[$i]}" "${w}" "left"
        done
        printf '\n'
      fi
      if [[ -n "${rows_raw}" ]]; then
        local row
        while IFS= read -r row; do
          IFS=$'\x01' read -ra cells <<<"${row}"
          for i in "${!cells[@]}"; do
            if ((i > 0)); then
              printf '  '
            fi
            local w="${_AB_TBL_WIDTHS_TMP["${i}"]:-4}"
            local align
            align="$(_ab_tbl_get_align "${id}" "${i}")"
            _ab_tbl_pad "${cells[$i]}" "${w}" "${align}"
          done
          printf '\n'
        done < <(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n' | grep -v '^$')
      fi
      ;;
  esac

  unset _AB_TBL_WIDTHS_TMP
}

# ---------------------------------------------------------------------------
# ab::table::render_csv NAME [DELIMITER]
# ---------------------------------------------------------------------------
ab::table::render_csv() {
  local id="$1" delim="${2:-,}"
  _ab_tbl_sort_rows "${id}"
  local headers="${_AB_TBL_HEADERS["${id}"]:-}"
  local rows_raw="${_AB_TBL_ROWS["${id}"]:-}"

  if [[ -n "${headers}" ]]; then
    printf '%s\n' "${headers//$'\x01'/${delim}}"
  fi
  if [[ -n "${rows_raw}" ]]; then
    local row
    while IFS= read -r row; do
      [[ -z "${row}" ]] && continue
      printf '%s\n' "${row//$'\x01'/${delim}}"
    done < <(printf '%s\n' "${rows_raw}" | tr $'\x02' '\n')
  fi
}

# ---------------------------------------------------------------------------
# ab::table::render_tsv NAME
# ---------------------------------------------------------------------------
ab::table::render_tsv() {
  ab::table::render_csv "$1" $'\t'
}

# ---------------------------------------------------------------------------
# ab::table::from_csv NAME CSV_FILE [DELIMITER]
# ---------------------------------------------------------------------------
ab::table::from_csv() {
  local id="$1" file="$2" delim="${3:-,}"
  [[ ! -f "${file}" ]] && return 1
  local first=1
  local line
  while IFS= read -r line; do
    IFS="${delim}" read -ra cells <<<"${line}"
    if ((first)); then
      ab::table::add_header "${id}" "${cells[@]}"
      first=0
    else
      ab::table::add_row "${id}" "${cells[@]}"
    fi
  done <"${file}"
}

# ---------------------------------------------------------------------------
# ab::table::from_tsv NAME TSV_FILE
# ---------------------------------------------------------------------------
ab::table::from_tsv() {
  ab::table::from_csv "$1" "$2" $'\t'
}

# ---------------------------------------------------------------------------
# ab::table::clear NAME — remove all rows, keep headers
# ---------------------------------------------------------------------------
ab::table::clear() {
  local id="$1"
  _AB_TBL_ROWS["${id}"]=""
  _AB_TBL_ROW_COUNT["${id}"]=0
}

# ---------------------------------------------------------------------------
# ab::table::destroy NAME
# ---------------------------------------------------------------------------
ab::table::destroy() {
  local id="$1"
  unset "_AB_TBL_HEADERS[${id}]" "_AB_TBL_ROWS[${id}]" \
    "_AB_TBL_ROW_COUNT[${id}]" "_AB_TBL_COL_COUNT[${id}]" \
    "_AB_TBL_STYLE[${id}]" "_AB_TBL_ALIGN[${id}]" \
    "_AB_TBL_SORT_COL[${id}]" "_AB_TBL_SORT_DIR[${id}]"
}
