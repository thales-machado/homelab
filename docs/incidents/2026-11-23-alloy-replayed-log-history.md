# Alloy replayed the full log history on every update

## Summary

Every Watchtower update of Grafana Alloy re-read every log from the beginning. Loki rejected whatever was past its retention window with 400, dropping the whole batch.

## Root cause

Alloy keeps its read positions in `--storage.path`, which was not persisted.

## Fix

`--storage.path` bind-mounted to `/opt/apps/grafana-alloy`.

## Rule it produced

Any log shipper keeps its positions on a bind mount. See "Cluster logs" in [k8s/README.md](../../k8s/README.md).
