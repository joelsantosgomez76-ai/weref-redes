# Se ejecuta UNA vez en tu ordenador para dar permiso al programa en tu cuenta de X.
# Las claves las escribes aqui, en tu terminal. No se guardan en ningun fichero ni se muestran.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$vuelta = 'http://127.0.0.1:8723/callback'
$permisos = 'tweet.read tweet.write users.read media offline.access'

$oculto = Read-Host 'Pega el Client ID de X' -AsSecureString
$id = (New-Object Net.NetworkCredential('', $oculto)).Password.Trim()
$seguro = Read-Host 'Pega el Client Secret de X' -AsSecureString
$secreto = (New-Object Net.NetworkCredential('', $seguro)).Password.Trim()

function Azar($n){
  $b = New-Object byte[] $n
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  return [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}
$verificador = Azar 48
$marca = Azar 24
$huella = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($verificador))
$reto = [Convert]::ToBase64String($huella).TrimEnd('=').Replace('+', '-').Replace('/', '_')

$url = 'https://x.com/i/oauth2/authorize?response_type=code' +
  "&client_id=$([Uri]::EscapeDataString($id))&redirect_uri=$([Uri]::EscapeDataString($vuelta))" +
  "&scope=$([Uri]::EscapeDataString($permisos))&state=$marca&code_challenge=$reto&code_challenge_method=S256"

$escucha = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 8723)
$escucha.Start()
try {
  Write-Host 'Se abre X en tu navegador: comprueba que es tu cuenta @weref_es y pulsa autorizar.'
  Start-Process $url
  $limite = (Get-Date).AddMinutes(5)
  $codigo = $null
  while(-not $codigo){
    while(-not $escucha.Pending()){
      if((Get-Date) -gt $limite){ throw 'Han pasado 5 minutos sin respuesta' }
      Start-Sleep -Milliseconds 200
    }
    $cliente = $escucha.AcceptTcpClient()
    $flujo = $cliente.GetStream()
    $linea = (New-Object IO.StreamReader($flujo)).ReadLine()
    $pagina = "HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nConnection: close`r`n`r`n<p>Listo. Vuelve a la terminal.</p>"
    $bytes = [Text.Encoding]::UTF8.GetBytes($pagina)
    $flujo.Write($bytes, 0, $bytes.Length)
    $cliente.Close()
    if($linea -match '[?&]error=([^& ]+)'){ throw "X no ha dado permiso: $($Matches[1])" }
    if($linea -match '[?&]state=([^& ]+)' -and $Matches[1] -eq $marca -and $linea -match '[?&]code=([^& ]+)'){ $codigo = [Uri]::UnescapeDataString($Matches[1]) }
  }
} finally { $escucha.Stop() }

$basico = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($id):$($secreto)"))
$r = Invoke-RestMethod -Method Post -Uri 'https://api.x.com/2/oauth2/token' -Headers @{ Authorization = "Basic $basico" } -ContentType 'application/x-www-form-urlencoded' -Body @{ code = $codigo; grant_type = 'authorization_code'; redirect_uri = $vuelta; code_verifier = $verificador }
if(-not $r.refresh_token){ throw 'X no ha devuelto el permiso permanente (offline.access)' }

Set-Clipboard -Value $r.refresh_token
Write-Host ''
Write-Host 'El permiso esta copiado en el portapapeles.'
Write-Host 'Pegalo en GitHub, en el secreto X_REFRESH_TOKEN.'
Read-Host 'Cuando lo hayas pegado, pulsa Intro para borrar el portapapeles' | Out-Null
Set-Clipboard -Value ' '
Write-Host 'Hecho.'
