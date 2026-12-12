_default:
    @just --list

alias dp := deploy
alias rl := release

# bump version to next prerelease (beta)
bump:
  gfl bump prerelease --preid beta

# deploy current version via ossdep
deploy:
  ossdep deploy

# bump prerelease version then deploy
release: bump deploy
