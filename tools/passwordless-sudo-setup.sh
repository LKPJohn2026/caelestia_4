#!/usr/bin/env bash
# caelestia4: sets up the "Passwordless sudo" button (the utilities panel and Nexus > Updates), like Omarchy's: for 15
# minutes, 1 hour, 4 hours or until the computer restarts, sudo asks the account that turned it on for no password. This
# turns nothing on. It installs what the button needs, once, all of it root's own:
#   - /usr/local/lib/caelestia4/passwordless-sudo, a copy of tools/passwordless-sudo/passwordless-sudo.sh, which says
#     how a grant works and ends;
#   - /etc/sudoers.d/zz-caelestia4-passwordless, which includes the rules in /run/caelestia4-sudo/rules (none until the
#     button is used). It names no account: anyone who may already run everything through sudo can use the button, for
#     their own account;
#   - /etc/tmpfiles.d/caelestia4-passwordless-sudo.conf, which makes that folder at boot, with nothing in it;
#   - /etc/polkit-1/actions/org.caelestia4.passwordless-sudo.policy: turning it on asks for the password every time and
#     says what for (/etc: read by polkit like the packages' folder in /usr/share, which is pacman's);
#   - a stamp next to the helper, readable by everyone: the shell shows the button once it is there.
#
#   sudo tools/passwordless-sudo-setup.sh enable    (again after an update of the repo: status says when. A grant that is
#                                                   on stays on)
#   sudo tools/passwordless-sudo-setup.sh disable   (ends every grant first)
#   tools/passwordless-sudo-setup.sh status         on (set up; not whether a grant is on); outdated (installed from
#                                                   another version of this repo, or a part is missing: enable again); off
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
src=$here/passwordless-sudo/passwordless-sudo.sh
root=""
if [[ $(id -u) -eq 0 ]]; then
  # (sudo may keep the account's own PATH: nothing of it runs as root)
  export PATH=/usr/bin:/bin
else
  root=${C4_SUDO_ROOT:-} # (tests: everything goes under this folder instead of /; never as root)
fi
lib=$root/usr/local/lib/caelestia4
helper=$lib/passwordless-sudo
stamp_file=$lib/passwordless-sudo.stamp
include_file=$root/etc/sudoers.d/zz-caelestia4-passwordless
tmpfiles_file=$root/etc/tmpfiles.d/caelestia4-passwordless-sudo.conf
action=org.caelestia4.passwordless-sudo
action_dir=$root/etc/polkit-1/actions
action_file=$action_dir/$action.policy
run_dir=$root/run/caelestia4-sudo
unit=caelestia4-passwordless-sudo

usage() {
  echo "Usage: sudo $0 enable|disable, or $0 status" >&2
  exit 2
}

require_root() {
  [[ $(id -u) -eq 0 || -n $root ]] || { echo "Run this with sudo: sudo $0 $1" >&2; exit 1; }
}

# This clone's version of everything enable installs: the helper, and this tool, which writes the rest
stamp() { cat "$src" "${BASH_SOURCE[0]}" | sha256sum | cut -d' ' -f1; }

# (The sudoers folder can't be read without root; the rest can)
status() {
  local hash=""
  if [[ ! -f $stamp_file ]]; then
    echo "off"
    return
  fi
  read -r hash <"$stamp_file" 2>/dev/null || true
  if [[ $hash != "$(stamp)" || ! -f $tmpfiles_file || ! -f $action_file ]] || ! cmp -s "$src" "$helper"; then
    echo "outdated"
  else
    echo "on"
  fi
}

# Whether everything sudo reads still parses
check_sudoers() {
  if [[ -n $root ]]; then visudo -cf "$root/etc/sudoers" >/dev/null; else visudo -c >/dev/null; fi
}

# Every grant's rule, state and timer. The helper does it, one at a time with any change that is running; whatever it
# left (a broken or missing one), the rest does
end_grants() {
  if [[ -z $root ]]; then
    [[ ! -x $helper ]] || "$helper" off-all >/dev/null || echo "The helper couldn't end the grants: done here." >&2
    systemctl stop "$unit-*.timer" "$unit-*.service" 2>/dev/null || true
  fi
  rm -f -- "$run_dir/rules/uid-"* "$run_dir/rules/.new-"* "$run_dir/state-"* "$run_dir/.state-"*
}

# install_file MODE DEST: stdin, put there whole. The name it is written under starts and is cut with a dot: sudo,
# polkit and tmpfiles.d all leave it alone until it is renamed
install_file() {
  local new
  [[ -d $(dirname "$2") ]] || install -d -m 0755 "$(dirname "$2")"
  new=$(dirname "$2")/.$(basename "$2").new
  install -m "$1" /dev/stdin "$new"
  mv -fT -- "$new" "$2"
}

# The include out again, and with it every grant: left there, their rules would hold again after a later enable
drop_include() {
  rm -f "${tmp:?}" "${include_file:?}"
  end_grants
  rm -f "$stamp_file"
}

write_action() {
  install_file 0644 "$action_file" <<EOT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<!-- Made by caelestia_4's tools/passwordless-sudo-setup.sh (disable with it). The password every time (auth_admin, never
     auth_admin_keep: a password given for something else, or a moment ago, must not be enough), and only from the
     session in use. Only turning it on: with any other argument pkexec uses its own general action. -->
<policyconfig>
  <vendor>caelestia_4</vendor>
  <action id="$action">
    <description>Passwordless sudo for a while</description>
    <description xml:lang="vi">sudo không cần mật khẩu trong một khoảng thời gian</description>
    <description xml:lang="ja">しばらくの間、パスワードなしでsudoを使用</description>
    <description xml:lang="ko">일정 시간 동안 암호 없이 sudo 사용</description>
    <description xml:lang="zh_CN">在一段时间内免密码使用 sudo</description>
    <description xml:lang="zh_TW">在一段時間內免密碼使用 sudo</description>
    <message>Let every program under your account use sudo without a password, for the time you chose? During that time, any of them can change anything on this computer.</message>
    <message xml:lang="vi">Cho mọi chương trình chạy dưới tài khoản của bạn dùng sudo không cần mật khẩu, trong khoảng thời gian bạn đã chọn? Trong thời gian đó, bất kỳ chương trình nào trong số này cũng có thể thay đổi mọi thứ trên máy này.</message>
    <message xml:lang="ja">選択した時間中、あなたのアカウントで動作するすべてのプログラムに、パスワードなしでのsudoの使用を許可しますか？その間は、どのプログラムもこのPCのあらゆるものを変更できます。</message>
    <message xml:lang="ko">선택한 시간 동안 이 계정으로 실행되는 모든 프로그램이 암호 없이 sudo를 사용하도록 허용할까요? 그동안에는 어떤 프로그램이든 이 컴퓨터의 모든 것을 바꿀 수 있습니다.</message>
    <message xml:lang="zh_CN">要允许你账户下的所有程序在所选时间内免密码使用 sudo 吗？在此期间，其中任何程序都可以更改这台电脑上的任何内容。</message>
    <message xml:lang="zh_TW">要允許你帳號下的所有程式在所選時間內免密碼使用 sudo 嗎？在此期間，其中任何程式都可以更改這台電腦上的任何內容。</message>
    <icon_name>dialog-warning</icon_name>
    <defaults>
      <allow_any>no</allow_any>
      <allow_inactive>no</allow_inactive>
      <allow_active>auth_admin</allow_active>
    </defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/local/lib/caelestia4/passwordless-sudo</annotate>
    <annotate key="org.freedesktop.policykit.exec.argv1">on</annotate>
  </action>
</policyconfig>
EOT
}

# Whether polkit knows the action. It watches its folders, but notices one that is new only after some seconds, and not
# what was already in it: the file is put there again until it does
polkit_knows() {
  local i
  for ((i = 1; i <= 15; i++)); do
    if pkaction --action-id "$action" >/dev/null 2>&1; then return 0; fi
    sleep 1
    ((i % 5)) || write_action
  done
  return 1
}

case "${1:-}" in
  enable)
    require_root enable
    # Everything that can be checked first, before anything changes
    bash -n "$src" || { echo "$src doesn't parse: nothing changed." >&2; exit 1; }
    check_sudoers || { echo "The sudoers files have an error already (see above; sudo visudo -c): nothing changed." >&2; exit 1; }
    tmp=$(mktemp)
    trap 'rm -f "${tmp:?}"' EXIT
    printf '#1000 ALL=(ALL:ALL) NOTAFTER=20300101000000Z NOPASSWD: ALL\n' >"$tmp"
    visudo -cqf "$tmp" >/dev/null 2>&1 || { echo "This sudo can't end a rule by itself (NOTAFTER): nothing changed." >&2; exit 1; }
    rm -f "$tmp"

    # The helper, root's own copy (the repo's folder belongs to the account). Replaced in one step: the timer of a grant
    # that is on may start it at any moment
    install_file 0755 "$helper" <"$src"

    # The folder of the grants. The lines with ! count only at boot: they empty it, as a soft-reboot keeps /run. Without
    # them now, a grant that is on stays as it is
    install_file 0644 "$tmpfiles_file" <<EOT
# Made by caelestia_4's tools/passwordless-sudo-setup.sh: where passwordless sudo keeps its rules (root's) and says until
# when they hold (for the shell). Emptied at boot, a soft-reboot's too, which keeps /run
d /run/caelestia4-sudo 0755 root root -
d /run/caelestia4-sudo/rules 0750 root root -
r! /run/caelestia4-sudo/rules/uid-*
r! /run/caelestia4-sudo/rules/.new-*
r! /run/caelestia4-sudo/state-*
r! /run/caelestia4-sudo/.state-*
EOT
    if [[ -n $root ]]; then
      install -d -m 0755 "$run_dir"
      install -d -m 0750 "$run_dir/rules"
    else
      systemd-tmpfiles --create "$tmpfiles_file"
    fi

    # The include. (A dot in the name: sudo doesn't read the file until it has passed visudo and is renamed.) sudo must
    # keep working: if all of it together doesn't parse any more, the include goes again, and any grant with it
    tmp=$(mktemp "$(dirname "$include_file")/.caelestia4-passwordless.XXXXXX")
    cat >"$tmp" <<EOT
# Made by caelestia_4's tools/passwordless-sudo-setup.sh (disable with it, or delete this file). Passwordless sudo for a
# while: the rules are in memory only, one for each account that turned it on, and there is none while it is off
@includedir $run_dir/rules
EOT
    chmod 0440 "$tmp"
    [[ -n $root ]] || chown root:root "$tmp"
    visudo -cf "$tmp" >/dev/null || { echo "visudo refused the include: passwordless sudo isn't set up." >&2; exit 1; }
    # (From the rename to the check's answer, any way out takes the include away)
    trap drop_include EXIT
    trap 'exit 1' HUP INT TERM
    mv -fT -- "$tmp" "$include_file"
    if ! check_sudoers; then
      echo "With the include, sudo's files don't parse (see above): it is removed again, and a grant that was on has ended." >&2
      exit 1
    fi
    trap - EXIT HUP INT TERM

    write_action
    known=1
    [[ -n $root ]] || polkit_knows || known=""

    # Last, as the shell shows the button once it is there
    stamp | install_file 0644 "$stamp_file"
    echo "Set up: turn it on with the Passwordless sudo button (utilities panel, or Nexus > Updates). It is off until then."
    [[ -n $known ]] || echo "polkit hasn't read its new action yet: until the next restart the password dialog shows a general text." >&2
    ! compgen -G "$run_dir/state-*" >/dev/null || echo "Passwordless sudo is on now, and stays on until its time is over."
    echo "To undo: sudo $0 disable"
    ;;
  disable)
    require_root disable
    # The grants first, then what could make a new one, then whatever came in between
    end_grants
    rm -f "$include_file" "$stamp_file" "$helper" "$action_file" "$tmpfiles_file"
    rm -f "$lib/.passwordless-sudo.new" "$lib/.passwordless-sudo.stamp.new" "$action_dir/.$action.policy.new" \
      "$(dirname "$tmpfiles_file")/.$(basename "$tmpfiles_file").new" "$(dirname "$include_file")/.caelestia4-passwordless."*
    end_grants
    rm -rf "${run_dir:?}"
    # (Shared with the AUR and shutdown services' tools, and with other programs: removed only when empty)
    rmdir "$lib" "$action_dir" 2>/dev/null || true
    echo "Off: sudo asks for the password again, and the button is gone."
    ;;
  status)
    status
    ;;
  *)
    usage
    ;;
esac
