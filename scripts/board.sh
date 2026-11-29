#!/usr/bin/env bash
# Live ticket statuses from the GitHub Project board.
gh project item-list 1 --owner Raiyan-R11 --format json --limit 200 \
  | jq -r '.items[] | "#\(.content.number)\t\(.status // "No status")\t\(.title)"' \
  | sort -t'#' -k2 -n
