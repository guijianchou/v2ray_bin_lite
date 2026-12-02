#!/bin/sh
# A persistent inode serializes apply/stop/restore/core installation. Never unlink it.
# Use POSIX single-digit fd 8 (compatible with BusyBox ash, dash and bash).
ss_lifecycle_lock(){
	LOCK_FILE=${LOCK_FILE:-/var/lock/koolss.lock}
	case "${SS_LIFECYCLE_LOCK_HELD:-}" in
		''|*[!0-9]*) ;;
		*)
			# Only accept a lock inherited from the still-live owning shell.
			if [ "$LOCK_FILE" -ef /proc/$$/fd/8 ] &&
			   [ "$LOCK_FILE" -ef "/proc/$SS_LIFECYCLE_LOCK_HELD/fd/8" ]; then
				return 0
			fi
			;;
	esac
	exec 8>"$LOCK_FILE" || return 1
	flock -x 8 || { exec 8>&-; return 1; }
	SS_LIFECYCLE_LOCK_HELD=$$
	export SS_LIFECYCLE_LOCK_HELD
}

ss_lifecycle_unlock(){
	# A child must not release its parent's shared open-file-description lock.
	[ "${SS_LIFECYCLE_LOCK_HELD:-}" = "$$" ] || return 0
	flock -u 8
	exec 8>&-
	unset SS_LIFECYCLE_LOCK_HELD
}
