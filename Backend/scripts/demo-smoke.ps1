# End-to-end smoke test of the demo path:
# login -> prestation -> devis -> validation -> facture -> paiement -> portail client -> dashboard.
# Usage (from Backend/, after demo-reset.ps1):
#   powershell -ExecutionPolicy Bypass -File .\scripts\demo-smoke.ps1
param(
    [string]$BaseUrl = "http://localhost:8070",
    [string]$PrestataireEmail = "decorateur@facturepro.cm",
    [string]$PrestatairePassword = "1234",
    [string]$AdminEmail = "admin@facturepro.cm",
    [string]$AdminPassword = "1234",
    [string]$ClientEmail = "client@facturepro.cm",
    [string]$ClientPassword = "1234"
)

$ErrorActionPreference = "Stop"

function Invoke-Api {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [object]$Body,
        [string]$Token
    )

    $headers = @{}
    if ($Token) {
        $headers["Authorization"] = "Bearer $Token"
    }

    $params = @{
        Uri        = "$BaseUrl$Path"
        Method     = $Method
        Headers    = $headers
        # Render gratuit : le premier appel peut prendre ~50 s (reveil).
        TimeoutSec = 90
    }

    if ($null -ne $Body) {
        $params["ContentType"] = "application/json; charset=utf-8"
        $params["Body"] = ($Body | ConvertTo-Json -Depth 8 -Compress)
    }

    try {
        return Invoke-RestMethod @params
    } catch {
        $status = "?"
        $details = $_.Exception.Message

        if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
            $details = $_.ErrorDetails.Message
        }

        $response = $_.Exception.Response
        if ($null -ne $response) {
            try { $status = [int]$response.StatusCode } catch { }

            try {
                $stream = $response.GetResponseStream()
                if ($null -ne $stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    $details = $reader.ReadToEnd()
                    $reader.Dispose()
                }
            } catch {
                try {
                    if ($response.Content) {
                        $details = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                    }
                } catch { }
            }
        }

        throw "HTTP $status sur $Method $Path : $details"
    }
}

function Get-Token {
    param([string]$Email, [string]$Password)

    $auth = Invoke-Api -Method "POST" -Path "/api/auth/login" -Body @{
        email = $Email
        motDePasse = $Password
    }

    if (-not $auth.token) {
        throw "Login sans token pour $Email"
    }
    return $auth.token
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw $Message
    }
}

try {
    Write-Host "[1/6] Login des trois profils..."
    $prestataireToken = Get-Token $PrestataireEmail $PrestatairePassword
    $adminToken = Get-Token $AdminEmail $AdminPassword
    $clientToken = Get-Token $ClientEmail $ClientPassword

    Write-Host "[2/6] Recherche du client et du catalogue..."
    $clients = Invoke-Api -Method "GET" -Path "/api/prestataire/clients" -Token $prestataireToken
    $client = $clients | Where-Object { $_.email -eq $ClientEmail } | Select-Object -First 1
    if ($null -eq $client) {
        throw "Client de demonstration introuvable ($ClientEmail)."
    }

    $articles = Invoke-Api -Method "GET" -Path "/api/prestataire/articles" -Token $prestataireToken
    if ($articles.Count -lt 2) {
        throw "Catalogue insuffisant : au moins 2 articles sont necessaires."
    }
    $article1 = $articles[0]
    $article2 = $articles[1]

    Write-Host "[3/6] Creation d'une prestation et d'un devis..."
    $dateEvenement = (Get-Date).AddDays(30).ToString("yyyy-MM-dd")
    $prestation = Invoke-Api -Method "POST" -Path "/api/prestataire/prestations" -Token $prestataireToken -Body @{
        typeEvenement = "MARIAGE"
        dateEvenement = $dateEvenement
        lieu = "Yaounde - Salle de demonstration"
        description = "Parcours de demonstration automatise"
        clientId = $client.id
    }

    $devis = Invoke-Api -Method "POST" -Path "/api/prestataire/devis" -Token $prestataireToken -Body @{
        prestationId = $prestation.id
        lignes = @(
            @{ articleId = $article1.id; quantite = 2 },
            @{ articleId = $article2.id; quantite = 1 }
        )
    }

    Write-Host "[4/6] Validation du devis, facture et paiement..."
    $devisValide = Invoke-Api -Method "PUT" -Path "/api/prestataire/devis/$($devis.id)/statut?statut=VALIDE" -Token $prestataireToken
    $facture = Invoke-Api -Method "POST" -Path "/api/prestataire/factures/generer/$($devis.id)" -Token $prestataireToken
    $paiement = Invoke-Api -Method "POST" -Path "/api/prestataire/paiements" -Token $prestataireToken -Body @{
        factureId = $facture.id
        montant = $facture.montantTotal
        modePaiement = "CASH"
        datePaiement = (Get-Date).ToString("yyyy-MM-dd")
    }
    $facturePayee = Invoke-Api -Method "GET" -Path "/api/prestataire/factures/$($facture.id)" -Token $prestataireToken

    Write-Host "[5/6] Verification du portail client et du dashboard..."
    $mesDevis = Invoke-Api -Method "GET" -Path "/api/client/mes-devis" -Token $clientToken
    $mesFactures = Invoke-Api -Method "GET" -Path "/api/client/mes-factures" -Token $clientToken
    $notifications = Invoke-Api -Method "GET" -Path "/api/client/notifications" -Token $clientToken
    $dashboard = Invoke-Api -Method "GET" -Path "/api/admin/dashboard" -Token $adminToken

    Write-Host "[6/6] Assertions..."
    Assert-True ($devisValide.statutDevis -eq "VALIDE") "Le devis #$($devis.id) n'est pas VALIDE."
    Assert-True ($facture.statutFacture -eq "EN_ATTENTE") "La facture #$($facture.id) n'est pas EN_ATTENTE a la generation."
    Assert-True ($facturePayee.statutFacture -eq "PAYE") "La facture #$($facture.id) n'est pas PAYE apres paiement."
    Assert-True ([decimal]$paiement.montant -eq [decimal]$facture.montantTotal) "Le montant du paiement ne correspond pas a la facture."
    Assert-True (@($mesDevis | Where-Object { $_.id -eq $devis.id }).Count -ge 1) "Le devis n'apparait pas dans le portail client."
    Assert-True (@($mesFactures | Where-Object { $_.id -eq $facture.id }).Count -ge 1) "La facture n'apparait pas dans le portail client."
    Assert-True ($notifications.Count -ge 1) "Aucune notification client n'a ete creee."
    Assert-True ($null -ne $dashboard.totalClients) "Le dashboard ne renvoie pas totalClients."

    Write-Host ""
    Write-Host "SMOKE OK" -ForegroundColor Green
    Write-Host "  Prestation : #$($prestation.id) - $($prestation.typeEvenement) - $($prestation.lieu)"
    Write-Host "  Devis      : #$($devis.id) - $($devis.montantTotal) XAF - $($devisValide.statutDevis)"
    Write-Host "  Facture    : #$($facture.id) - $($facture.montantTotal) XAF - $($facturePayee.statutFacture)"
    Write-Host "  Paiement   : #$($paiement.id) - $($paiement.montant) XAF - $($paiement.modePaiement)"
    Write-Host "  Client     : $($mesDevis.Count) devis, $($mesFactures.Count) factures, $($notifications.Count) notifications"
    Write-Host "  Dashboard  : $($dashboard.totalClients) clients, CA $($dashboard.chiffreAffaires) XAF"
} catch {
    Write-Host ""
    Write-Host "SMOKE ECHEC: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
