#!/bin/bash
# Removes certificate holder names, team names and email addresses from Apple tool output.
sed -E \
  -e 's/((Apple|iPhone|iOS|Mac)[A-Za-z ]*(Distribution|Development|Developer)): [^("]*/\1: [redacted] /g' \
  -e 's/([Tt]eam|[Aa]ccount|[Pp]rovider) "[^"]*"/\1 "[redacted]"/g' \
  -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/[redacted]/g'
