param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
    [string]$Name,
    [string]$Revision = 'HEAD',
    [string]$SshKey = "$env:USERPROFILE/.ssh/orin_neuroprefetcher"
)

$ErrorActionPreference = 'Stop'
$repo = (git -C $PSScriptRoot rev-parse --show-toplevel)
if ($LASTEXITCODE -ne 0) { throw 'Cannot locate the Git repository.' }
$commit = (git -C $repo rev-parse --verify "$Revision^{commit}")
if ($LASTEXITCODE -ne 0) { throw "Unknown commit: $Revision" }
if (git -C $repo status --porcelain) {
    Write-Warning 'The deployment contains the committed revision only. Local modifications are excluded.'
}
$hostName = 'nvidia@10.87.75.185'
$sshOptions = @('-i', $SshKey, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes',
    '-o', 'UpdateHostKeys=no', '-o', 'ConnectTimeout=10')
$transferDir = Join-Path (Split-Path $repo -Parent) '部署临时/QoServe_ORIN/transfers'
New-Item -ItemType Directory -Force -Path $transferDir | Out-Null
$archive = Join-Path $transferDir "$Name-$commit.tar"
if (Test-Path -LiteralPath $archive) { throw "Archive already exists: $archive" }
git -c core.autocrlf=false -C $repo archive --format=tar "--output=$archive" $commit
if ($LASTEXITCODE -ne 0) { throw 'Failed to archive the commit.' }
$sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash.ToLowerInvariant()
$remote = "ctl/QoServe_ORIN/deployments/$Name"
ssh @sshOptions $hostName "mkdir -p ctl/QoServe_ORIN/deployments && mkdir $remote"
if ($LASTEXITCODE -ne 0) { throw "Cannot create remote directory $remote. It may already exist." }
scp @sshOptions $archive "${hostName}:${remote}/source.tar"
if ($LASTEXITCODE -ne 0) { throw "Upload failed. Inspect $remote before retrying." }
$command = "cd $remote && printf '%s  source.tar\n' '$sha256' | sha256sum -c - && mkdir source && tar -xf source.tar -C source && printf '%s\n' '$commit' > COMMIT && printf '%s\n' '$sha256' > ARCHIVE_SHA256"
ssh @sshOptions $hostName $command
if ($LASTEXITCODE -ne 0) { throw "Remote verification or extraction failed in $remote." }
Write-Output "Commit: $commit"
Write-Output "Archive: $archive"
Write-Output "Remote source: /home/nvidia/$remote/source"
Write-Output 'Activate the QoServe environment and use the remote source as the working directory before running experiments.'
