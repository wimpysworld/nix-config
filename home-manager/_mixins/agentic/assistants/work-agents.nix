# Commands and skills that the private work repository delivers from
# ~/Chainguard/.agents/ on work hosts. The assistants module links the files,
# and the Codex module enables the skills, so both read this one list.
{ lib }:
let
  skillFiles = [
    "skills/self-review/SKILL.md"
    "skills/self-review/references/cycle-mechanics.md"
    "skills/slack/SKILL.md"
    "skills/slack/references/output.md"
    "skills/slack/references/targets.md"
    "skills/work-order-format/SKILL.md"
  ];
in
{
  commands = [
    "daily-update"
    "draft-self-review"
    "gather-review-data"
    "review-open-source-attestation"
    "weekly-update"
    "work-order-create"
    "work-order-next"
    "work-order-plan"
    "work-order-update"
    "wtb"
  ];
  inherit skillFiles;
  skills = lib.unique (map (path: builtins.elemAt (lib.splitString "/" path) 1) skillFiles);
}
