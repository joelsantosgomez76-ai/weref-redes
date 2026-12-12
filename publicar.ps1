# Publica en Instagram y X lo que toque segun calendario.json.
# Sin -Publicar es un ensayo: no llama a ninguna red ni cambia nada.
param(
  [switch]$Publicar,
  [switch]$Probar,                      # solo comprueba las claves: no publica nada
  [string]$Ahora,                       # solo para pruebas: 'yyyy-MM-dd HH:mm' hora de Madrid
  [string]$Raiz = $PSScriptRoot,
  [int]$HorasMargen = 6                 # pasado este retraso, ya no se publica
)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$IG = 'https://graph.facebook.com/v27.0'    # Instagram API con "Unified login"
$CUENTA_IG = 'weref_es'                      # solo se publica en esta cuenta
$X = 'https://api.x.com/2'
$problemas = New-Object Collections.ArrayList
$cache = @{}

function Problema($texto){ [void]$problemas.Add($texto); Write-Host "PROBLEMA: $texto" }

function Ahora-Madrid {
  if($Ahora){ return [datetime]::ParseExact($Ahora, 'yyyy-MM-dd HH:mm', $inv) }
  try { $zona = [TimeZoneInfo]::FindSystemTimeZoneById('Europe/Madrid') }
  catch { $zona = [TimeZoneInfo]::FindSystemTimeZoneById('Romance Standard Time') }
  return [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow, $zona)
}

# --- unica puerta de salida a internet (las pruebas la sustituyen) ---
function Llamar($metodo, $url, $cabeceras, $cuerpo, $tipo){
  if($global:Simulacro){ return & $global:Simulacro.Http $metodo $url $cuerpo }
  $p = @{ Method = $metodo; Uri = $url; TimeoutSec = 120 }
  if($cabeceras){ $p.Headers = $cabeceras }
  if($null -ne $cuerpo){
    if($tipo -eq 'formulario'){ $p.Body = $cuerpo; $p.ContentType = 'application/x-www-form-urlencoded' }
    else { $p.Body = $utf8.GetBytes(($cuerpo | ConvertTo-Json -Depth 6 -Compress)); $p.ContentType = 'application/json; charset=utf-8' }
  }
  try { return Invoke-RestMethod @p }
  catch {
    $detalle = "$($_.ErrorDetails.Message)"
    if($detalle.Length -gt 400){ $detalle = $detalle.Substring(0, 400) }
    throw "$($_.Exception.Message) $detalle"
  }
}

# --- secretos de GitHub ---
function Puede-GuardarSecretos {
  if($global:Simulacro){ return $true }
  if(-not $env:GH_TOKEN -or -not (Get-Command gh -ErrorAction SilentlyContinue)){ return $false }
  $previo = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  gh secret list 2>&1 | Out-Null
  $bien = ($LASTEXITCODE -eq 0)
  $ErrorActionPreference = $previo
  return $bien
}
function Guardar-Secreto($nombre, $valor){
  if($global:Simulacro){ & $global:Simulacro.Secreto $nombre $valor; return }
  $valor | gh secret set $nombre | Out-Null
  if($LASTEXITCODE -ne 0){ throw "No se pudo guardar el secreto $nombre" }
}

# --- estado (lo ya enviado) ---
$rutaEstado = Join-Path $Raiz 'estado.json'
$estado = @{}
if(Test-Path $rutaEstado){
  $leido = [IO.File]::ReadAllText($rutaEstado, $utf8) | ConvertFrom-Json
  if($leido){ foreach($pr in $leido.PSObject.Properties){ $estado[$pr.Name] = $pr.Value } }
}
function Guardar-Estado {
  $orden = [ordered]@{}
  foreach($k in ($estado.Keys | Sort-Object)){ $orden[$k] = $estado[$k] }
  [IO.File]::WriteAllText($rutaEstado, ($orden | ConvertTo-Json -Depth 5), $utf8)
  if($env:GITHUB_ACTIONS -eq 'true' -and -not $global:Simulacro){
    $previo = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    git -C $Raiz add estado.json 2>&1 | Out-Null
    git -C $Raiz diff --cached --quiet
    if($LASTEXITCODE -ne 0){
      git -C $Raiz -c user.name=weref-redes -c user.email=noreply@we-ref.com commit -q -m 'estado' 2>&1 | Out-Null
      git -C $Raiz pull -q --rebase 2>&1 | Out-Null
      git -C $Raiz push -q 2>&1 | Out-Null
      if($LASTEXITCODE -ne 0){ $ErrorActionPreference = $previo; throw 'No se pudo guardar el estado en GitHub: paro para no publicar dos veces' }
    }
    $ErrorActionPreference = $previo
  }
}
function Marcar($id, $valor, $remoto, $detalle){
  $estado[$id] = [pscustomobject]@{ estado = $valor; cuando = (Ahora-Madrid).ToString('yyyy-MM-dd HH:mm', $inv); remoto = $remoto; detalle = $detalle }
}

# --- Instagram ---
function Ig-Cabeceras {
  if(-not $env:IG_TOKEN){ throw 'Falta el secreto IG_TOKEN' }
  return @{ Authorization = "Bearer $($env:IG_TOKEN)" }
}
function Ig-Id {
  if(-not $cache.igId){
    # Con este tipo de permiso, /me no es la cuenta de Instagram: hay que pedir las asignadas
    $r = Llamar 'Get' "$IG/me/assigned_instagram_accounts?fields=id,username" (Ig-Cabeceras)
    $mia = @($r.data | Where-Object { $_.username -eq $CUENTA_IG })
    if($mia.Count -ne 1){ throw "El permiso no da acceso a la cuenta @$CUENTA_IG" }
    $cache.igId = "$($mia[0].id)"
  }
  return $cache.igId
}
function Ig-Esperar($contenedor){
  for($i = 0; $i -lt 30; $i++){
    $r = Llamar 'Get' "$IG/$($contenedor)?fields=status_code" (Ig-Cabeceras)
    if($r.status_code -eq 'FINISHED'){ return }
    if($r.status_code -eq 'ERROR' -or $r.status_code -eq 'EXPIRED'){ throw "Instagram rechaza la imagen ($($r.status_code))" }
    if(-not $global:Simulacro){ Start-Sleep -Seconds 10 }
  }
  throw 'Instagram tarda demasiado en preparar la imagen'
}
function Ig-Preparar($p, $urls){
  $cuenta = Ig-Id
  $crear = "$IG/$cuenta/media"
  if($p.tipo -eq 'historia'){
    $c = Llamar 'Post' $crear (Ig-Cabeceras) @{ image_url = $urls[0]; media_type = 'STORIES' }
  } elseif($urls.Count -eq 1){
    $c = Llamar 'Post' $crear (Ig-Cabeceras) @{ image_url = $urls[0]; caption = $p.texto }
  } else {
    $hijos = @()
    foreach($u in $urls){ $h = Llamar 'Post' $crear (Ig-Cabeceras) @{ image_url = $u; is_carousel_item = $true }; $hijos += "$($h.id)" }
    $c = Llamar 'Post' $crear (Ig-Cabeceras) @{ media_type = 'CAROUSEL'; children = ($hijos -join ','); caption = $p.texto }
  }
  Ig-Esperar "$($c.id)"
  return "$($c.id)"
}
function Ig-Enviar($contenedor){
  $r = Llamar 'Post' "$IG/$(Ig-Id)/media_publish" (Ig-Cabeceras) @{ creation_id = $contenedor }
  if(-not $r.id){ throw 'Instagram no ha confirmado la publicacion' }
  return "$($r.id)"
}

# --- X ---
function X-Cabeceras {
  if(-not $cache.xAcceso){
    foreach($n in 'X_CLIENT_ID','X_CLIENT_SECRET','X_REFRESH_TOKEN'){ if(-not [Environment]::GetEnvironmentVariable($n)){ throw "Falta el secreto $n" } }
    # El permiso de X cambia en cada uso: si no se puede guardar el nuevo, no se gasta el actual
    if(-not (Puede-GuardarSecretos)){ throw 'No puedo guardar secretos (revisa GH_PAT): no toco el permiso de X' }
    $basico = [Convert]::ToBase64String($utf8.GetBytes("$($env:X_CLIENT_ID):$($env:X_CLIENT_SECRET)"))
    $r = Llamar 'Post' "$X/oauth2/token" @{ Authorization = "Basic $basico" } @{ grant_type = 'refresh_token'; refresh_token = $env:X_REFRESH_TOKEN } 'formulario'
    if(-not $r.access_token){ throw 'X no ha dado permiso de acceso' }
    $cache.xAcceso = $r.access_token
    if($r.refresh_token){
      try { Guardar-Secreto 'X_REFRESH_TOKEN' $r.refresh_token }
      catch { Problema 'El permiso nuevo de X no se ha guardado: habra que volver a autorizar con autorizar-x.ps1' }
    }
  }
  return @{ Authorization = "Bearer $($cache.xAcceso)" }
}
function X-Preparar($p, $ficheros){
  $ids = @()
  foreach($f in $ficheros){
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f))
    $r = Llamar 'Post' "$X/media/upload" (X-Cabeceras) @{ media = $b64; media_category = 'tweet_image'; media_type = 'image/jpeg' }
    if(-not $r.data.id){ throw 'X no ha aceptado la imagen' }
    $ids += "$($r.data.id)"
  }
  return ,$ids
}
function X-Enviar($p, $ids){
  $r = Llamar 'Post' "$X/tweets" (X-Cabeceras) @{ text = $p.texto; media = @{ media_ids = @($ids) } }
  if(-not $r.data.id){ throw 'X no ha confirmado la publicacion' }
  return "$($r.data.id)"
}

# --- prueba de conexion: entra en cada red que tenga claves y no publica nada ---
if($Probar){
  Write-Host 'PRUEBA DE CONEXION: no se publica nada'
  if($env:X_CLIENT_ID){
    try { [void](X-Cabeceras); Write-Host 'X: permiso correcto' } catch { Problema "X: $($_.Exception.Message)" }
  } else { Write-Host 'X: sin claves todavia' }
  if($env:IG_TOKEN){
    try { [void](Ig-Id); Write-Host "Instagram: permiso correcto para @$CUENTA_IG" } catch { Problema "Instagram: $($_.Exception.Message)" }
  } else { Write-Host 'Instagram: sin clave todavia' }
  Write-Host "Prueba terminada: $($problemas.Count) problema/s"
  if($problemas.Count){ exit 1 }
  exit 0
}

# --- recorrido del calendario ---
$cal = [IO.File]::ReadAllText((Join-Path $Raiz 'calendario.json'), $utf8) | ConvertFrom-Json
$hoy = Ahora-Madrid
$base = $env:IMAGES_BASE
if(-not $base){ $base = "https://raw.githubusercontent.com/$($env:GITHUB_REPOSITORY)/$($env:GITHUB_SHA)/" }
$ensayados = @{}
$hechas = 0
# Redes encendidas. Sin la variable REDES solo Instagram (X es de pago); para las dos: "instagram,x"
$redes = @(("$($env:REDES)" -split ',') | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
if(-not $redes.Count){ $redes = @('instagram') }

Write-Host ("Hora de Madrid: {0}. {1}" -f $hoy.ToString('yyyy-MM-dd HH:mm', $inv), $(if($Publicar){'PUBLICANDO'}else{'ENSAYO: no se publica nada'}))

foreach($p in @($cal.publicaciones)){
  $id = $p.id
  if($estado.ContainsKey($id)){
    if($Publicar -and $estado[$id].estado -eq 'enviando'){
      Marcar $id 'dudoso' $null 'Se corto a mitad de envio'
      Guardar-Estado
      Problema "$id se corto a mitad: mira en la red si salio. No lo reintento."
    }
    continue
  }
  if($redes -notcontains $p.red){ continue }
  $aprobada = [bool]$cal.tandas.($p.tanda).aprobada
  $hora = [datetime]::ParseExact($p.hora, 'yyyy-MM-dd HH:mm', $inv)
  if($hora -gt $hoy){ continue }
  if($Publicar -and -not $aprobada){ continue }

  if($p.depende_de){
    $antes = $estado[$p.depende_de]
    if($Publicar){
      if(-not $antes){ continue }
      if($antes.estado -ne 'publicado'){
        Marcar $id 'anulado' $null "No salio $($p.depende_de)"
        Guardar-Estado
        Problema "$id anulado porque no salio $($p.depende_de)"
        continue
      }
    } elseif(-not $ensayados[$p.depende_de] -and -not $antes){ continue }
  }

  if(($hoy - $hora).TotalHours -gt $HorasMargen){
    if($Publicar){
      Marcar $id 'caducado' $null "Tocaba el $($p.hora)"
      Guardar-Estado
      Problema "$id no se publica: tocaba el $($p.hora) y ya es tarde"
    }
    continue
  }

  $imagenes = @($p.imagenes)
  $ficheros = @($imagenes | ForEach-Object { Join-Path $Raiz $_ })
  $falta = @($ficheros | Where-Object { -not (Test-Path $_) })
  if($falta.Count){ Problema "$($id): falta la imagen $($falta[0])"; continue }

  if(-not $Publicar){
    $ensayados[$id] = $true
    Write-Host ("Publicaria {0} ({1}, {2} imagen/es){3}" -f $id, $p.hora, $imagenes.Count, $(if($aprobada){''}else{' [tanda SIN aprobar]'}))
    $hechas++
    continue
  }

  # 1) preparar (si falla, no ha salido nada: se reintenta en la siguiente vuelta)
  try {
    if($p.red -eq 'instagram'){ $listo = Ig-Preparar $p @($imagenes | ForEach-Object { $base + $_ }) }
    else { $listo = X-Preparar $p $ficheros }
  } catch { Problema "$($id): $($_.Exception.Message)"; continue }

  # 2) apuntar antes de enviar, para no publicar nunca dos veces
  Marcar $id 'enviando' $null $null
  Guardar-Estado
  try {
    if($p.red -eq 'instagram'){ $remoto = Ig-Enviar $listo } else { $remoto = X-Enviar $p $listo }
    Marcar $id 'publicado' $remoto $null
    Guardar-Estado
    Write-Host "Publicado $id"
    $hechas++
  } catch {
    Marcar $id 'dudoso' $null "$($_.Exception.Message)"
    Guardar-Estado
    Problema "$($id): fallo al enviar. Mira en la red si salio. $($_.Exception.Message)"
  }
}

# El permiso de Instagram dura lo que se elija al crear la configuracion en Meta.
# No se renueva solo: si caduca, la ejecucion sale en rojo.

Write-Host "Terminado: $hechas publicacion/es, $($problemas.Count) problema/s"
if($problemas.Count){ exit 1 }
exit 0
