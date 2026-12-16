if [[ -r "$HOME/.cargo/env" ]]; then
  . "$HOME/.cargo/env"
fi

export PATH="$HOME/.local/share/mise/shims:$PATH"

if [[ $(ulimit -Sn) = <0-4095> && $(ulimit -Hn) != <0-4095> ]]; then
  ulimit -Sn 4096
fi
