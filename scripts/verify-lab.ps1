<#
.SYNOPSIS
    Read-only health check for the SRV-DC01 lab domain controller.

.DESCRIPTION
    Runs the verification commands used throughout the lab and prints the
    results section by section. It makes no changes to the server.
    Run it in an elevated PowerShell session on SRV-DC01.

.EXAMPLE
    .\verify-lab.ps1
#>

function Show-Section($Title) {
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
}

Show-Section "Core services (should all be Running)"
Get-Service NTDS, DNS, DHCPServer, Netlogon, DFSR |
    Format-Table Name, Status, DisplayName -AutoSize

Show-Section "Domain"
Get-ADDomain | Format-List DNSRoot, NetBIOSName, PDCEmulator, DomainMode

Show-Section "DNS resolution (forward + reverse)"
Resolve-DnsName company.com -Server 192.168.1.10 -Type A |
    Format-Table Name, IPAddress -AutoSize
Resolve-DnsName 192.168.1.10 -Server 192.168.1.10 |
    Format-Table Name, NameHost -AutoSize

Show-Section "Users and group membership"
foreach ($group in 'IT-Users', 'HR-Users') {
    $members = (Get-ADGroupMember $group | Select-Object -ExpandProperty Name) -join ', '
    "{0,-10} -> {1}" -f $group, $members
}

Show-Section "DHCP (authorization, scope, options, leases)"
Get-DhcpServerInDC | Format-Table IPAddress, DnsName -AutoSize
Get-DhcpServerv4Scope | Format-Table ScopeId, Name, State, StartRange, EndRange, LeaseDuration -AutoSize
Get-DhcpServerv4OptionValue -ScopeId 192.168.1.0 | Format-Table OptionId, Name, Value -AutoSize
Get-DhcpServerv4Lease -ScopeId 192.168.1.0 | Format-Table IPAddress, HostName, AddressState -AutoSize

Show-Section "File share and NTFS permissions"
Get-SmbShare -Name CompanyData | Format-Table Name, Path -AutoSize
Get-SmbShareAccess -Name CompanyData | Format-Table AccountName, AccessControlType, AccessRight -AutoSize
(Get-Acl C:\Shares\CompanyData).Access |
    Format-Table IdentityReference, FileSystemRights, AccessControlType -AutoSize

Show-Section "Group Policy"
Get-ADDefaultDomainPasswordPolicy | Format-List MinPasswordLength, ComplexityEnabled
Get-GPInheritance -Target "OU=_Users,DC=company,DC=com" | Format-List GpoLinks, InheritedGpoLinks
"NETLOGON wallpaper present: " + (Test-Path \\company.com\NETLOGON\wallpaper.jpg)

Show-Section "Domain-joined computers"
Get-ADComputer -Filter * | Format-Table Name, DNSHostName, Enabled -AutoSize

Show-Section "DC diagnostics (no output = all tests passed)"
dcdiag /q

Show-Section "Recent System errors (last 10)"
Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2 } -MaxEvents 10 -ErrorAction SilentlyContinue |
    Format-Table TimeCreated, Id, ProviderName -AutoSize

Show-Section "Backups"
wbadmin get versions
