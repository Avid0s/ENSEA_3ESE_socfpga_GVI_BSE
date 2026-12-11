savedcmd_le_module.mod := printf '%s\n'   main.o | awk '!x[$$0]++ { print("./"$$0) }' > le_module.mod
