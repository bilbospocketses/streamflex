# The app f27-app.desktop launches (check 27): writes its arguments to ~/f27-args, one a line, which appears whole
printf '%s\n' "$@" > "$HOME/f27-args.part" && mv "$HOME/f27-args.part" "$HOME/f27-args"
