#!/usr/bin/env bash
if [ -L "${HOME}/.claude" ]; then
    return
fi
if [ ! -d "/devcontainer-state/claude" ]; then
    sudo mkdir -p "/devcontainer-state/claude"
    sudo chown "$(id -u):$(id -g)" "/devcontainer-state/claude"
fi
ln -s "/devcontainer-state/claude" "${HOME}/.claude"