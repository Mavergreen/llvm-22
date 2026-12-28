# platform: host-agnostic -- POSIX awk, run under LC_ALL=C (a notice may hold any bytes)
#   usage: LC_ALL=C awk -f notice-comments.awk SOURCE
#          Prints each /* */ comment of a C or C++ SOURCE that holds the word "copyright" in any case, whole and as
#          written, with a blank line after it. Exit 1 when there is none. A comment that opens inside a string
#          would fool it; build/stage-licenses.sh and update-recaulk.sh read only files listed by hand.
!inside && (at = index($0, "/*")) { inside = 1; text = ""; $0 = substr($0, at); opened = 1 }
inside {
  text = text $0 "\n"
  if (index(opened ? substr($0, 3) : $0, "*/")) {
    inside = 0
    if (tolower(text) ~ /copyright/) { printf "%s\n", text; found = 1 }
  }
  opened = 0
}
END { exit !found }
