# One command per release (docs/DEPLOYMENT.md). Examples:
#   .\scripts\release.ps1 plan --sha <main sha> --backend --web --label batch2 --client-id-from-live
#   .\scripts\release.ps1 show <plan id>
#   .\scripts\release.ps1 run <plan id> --via root      # option C: the owner runs this after approving
#   .\scripts\release.ps1 approve <plan id>             # option A: owner signs once ...
#   .\scripts\release.ps1 run <plan id> --via deploy    # ... then the agent runs it
#   .\scripts\release.ps1 inspect --sha <sha> --backend --web   # read-only dry run, no build
#   .\scripts\release.ps1 status | rollback <release>
$ErrorActionPreference = 'Stop'
& python "$PSScriptRoot\release\release.py" @args
exit $LASTEXITCODE
