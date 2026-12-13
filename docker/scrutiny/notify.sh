#!/bin/sh
# Called by Scrutiny for each alert (script:// notifier) with SCRUTINY_*
# variables; posts a plain French message to ntfy instead of the English one.
case "${SCRUTINY_FAILURE_TYPE:-}" in
  EmailTest)
    title="Test des alertes des disques"
    msg="Les alertes des disques arrivent bien." ;;
  *)
    title="Disque ${SCRUTINY_DEVICE_NAME:-?} en mauvaise santé"
    msg="Scrutiny signale un problème SMART sur ${SCRUTINY_DEVICE_NAME:-?} (numéro de série ${SCRUTINY_DEVICE_SERIAL:-?}). Détails sur https://dxp2800gt.tail457da5.ts.net:8210." ;;
esac
curl -sf -o /dev/null -H "Title: $title" -H "Priority: 4" --data-binary "$msg" "http://ntfy:80/$NTFY_TOPIC"
