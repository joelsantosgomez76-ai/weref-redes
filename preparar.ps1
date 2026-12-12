# En tu ordenador: mete una tanda en calendario.json y pasa sus imagenes a JPEG (Instagram no admite PNG).
#   preparar.ps1 -Tanda presentacion -Desde 2026-12-16
#   preparar.ps1 -Tanda semana-01 -Desde 2026-12-19
# -Aprobada solo despues de que el dueno haya dicho que si a ESA tanda con ESAS fechas.
param(
  [Parameter(Mandatory = $true)][string]$Tanda,
  [Parameter(Mandatory = $true)][string]$Desde,
  [switch]$Aprobada
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$raiz = $PSScriptRoot
$origen = Join-Path (Split-Path $raiz -Parent) $Tanda
$dia1 = [datetime]::ParseExact($Desde, 'yyyy-MM-dd', $inv)
function Leer($ruta){ [IO.File]::ReadAllText($ruta, [Text.Encoding]::UTF8) }

$destino = Join-Path $raiz "media\$Tanda"
if(Test-Path $destino){ Remove-Item $destino -Recurse -Force }
New-Item -ItemType Directory -Force $destino | Out-Null
$jpeg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$calidad = New-Object Drawing.Imaging.EncoderParameters(1)
$calidad.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]92)

function Jpg($nombre){
  $salida = Join-Path $destino "$nombre.jpg"
  if(-not (Test-Path $salida)){
    $img = [Drawing.Image]::FromFile((Join-Path $origen "$nombre.png"))
    try { $img.Save($salida, $jpeg, $calidad) } finally { $img.Dispose() }
  }
  return "media/$Tanda/$nombre.jpg"
}
function Cuando($dia, $hora){ return $dia1.AddDays($dia).ToString('yyyy-MM-dd', $inv) + " $hora" }

$lista = New-Object Collections.ArrayList
function Poner($id, $red, $tipo, $hora, $imagenes, $texto, $depende){
  if($red -eq 'x' -and $texto.Length -gt 280){ throw "$($id): el texto para X pasa de 280 letras ($($texto.Length))" }
  [void]$lista.Add([ordered]@{ id = "$Tanda/$id"; tanda = $Tanda; red = $red; tipo = $tipo; hora = $hora; imagenes = @($imagenes); texto = $texto; depende_de = $(if($depende){"$Tanda/$depende"}else{$null}) })
}

$textos = @([regex]::Matches((Leer (Join-Path $origen 'textos.md')), '(?s)```\r?\n(.*?)\r?\n```') | ForEach-Object { $_.Groups[1].Value.Replace("`r", '').Trim() })

if($Tanda -eq 'presentacion'){
  if($textos.Count -ne 6){ throw "Esperaba 6 textos en textos.md y hay $($textos.Count)" }
  $cuatro = 1..4 | ForEach-Object { "1-presentacion-$_" }
  $dias = @(
    @{ ig = @($cuatro | ForEach-Object { "$_-post" }); h = @($cuatro | ForEach-Object { "$_-historia" }); x = @($cuatro | ForEach-Object { "$_-post" }) },
    @{ ig = @('2-guias-post'); h = @('2-guias-historia'); x = @('2-guias-post') },
    @{ ig = @('3-que-veras-post'); h = @('3-que-veras-historia'); x = @('3-que-veras-x') }
  )
  for($d = 0; $d -lt 3; $d++){
    $n = "dia$($d + 1)"; $cuando = Cuando $d '10:00'
    Poner "$n-ig" 'instagram' 'publicacion' $cuando @($dias[$d].ig | ForEach-Object { Jpg $_ }) $textos[$d * 2] $null
    $previa = $null; $k = 0
    foreach($h in $dias[$d].h){ $k++; Poner "$n-historia$k" 'instagram' 'historia' $cuando @(Jpg $h) '' $previa; $previa = "$n-historia$k" }
    Poner "$n-x" 'x' 'post' $cuando @($dias[$d].x | ForEach-Object { Jpg $_ }) $textos[$d * 2 + 1] $null
  }
} else {
  $preguntas = Leer (Join-Path $origen 'preguntas.json') | ConvertFrom-Json
  $plantillas = Leer (Join-Path $raiz 'plantillas.json') | ConvertFrom-Json
  if($textos.Count -ne @($preguntas).Count){ throw "Hay $(@($preguntas).Count) preguntas y $($textos.Count) textos" }
  $i = 0
  foreach($p in $preguntas){
    $d = [int][math]::Floor($i / 2)
    if($i % 2 -eq 0){ $t = 'manana'; $hora = '10:00'; $horaR = '14:00' } else { $t = 'tarde'; $hora = '19:00'; $horaR = '21:00' }
    $n = "dia$($d + 1)-$t"; $cuando = Cuando $d $hora
    # Con explicacion tecnica (generar-tecnica.ps1) el carrusel son 3 laminas; X e historias no cambian
    $carrusel = @("$n-1-pregunta-post", "$n-2-respuesta-post")
    if(Test-Path (Join-Path $origen "$n-3-explicacion-post.png")){ $carrusel = @("$n-1-pregunta-post", "$n-2-solucion-post", "$n-3-explicacion-post") }
    Poner "$n-ig" 'instagram' 'publicacion' $cuando @($carrusel | ForEach-Object { Jpg $_ }) $textos[$i] $null
    Poner "$n-historia1" 'instagram' 'historia' $cuando @(Jpg "$n-1-pregunta-historia") '' $null
    Poner "$n-historia2" 'instagram' 'historia' $cuando @(Jpg "$n-2-respuesta-historia") '' "$n-historia1"
    Poner "$n-x-pregunta" 'x' 'post' $cuando @(Jpg "$n-1-pregunta-x") $plantillas.x_pregunta.Replace('{pregunta}', $p.q).Replace('{hora}', $horaR) $null
    Poner "$n-x-respuesta" 'x' 'post' (Cuando $d $horaR) @(Jpg "$n-2-respuesta-post") $plantillas.x_respuesta.Replace('{pregunta}', $p.q) "$n-x-pregunta"
    $i++
  }
}

# conservar las demas tandas
$rutaCal = Join-Path $raiz 'calendario.json'
$tandas = [ordered]@{}; $todo = @()
if(Test-Path $rutaCal){
  $cal = Leer $rutaCal | ConvertFrom-Json
  foreach($pr in $cal.tandas.PSObject.Properties){ if($pr.Name -ne $Tanda){ $tandas[$pr.Name] = $pr.Value } }
  $todo = @($cal.publicaciones | Where-Object { $_.tanda -ne $Tanda })
}
$tandas[$Tanda] = [ordered]@{ aprobada = [bool]$Aprobada }
$todo += @($lista.ToArray())
[IO.File]::WriteAllText($rutaCal, ([ordered]@{ tandas = $tandas; publicaciones = @($todo) } | ConvertTo-Json -Depth 6), $utf8)
Write-Host "$($Tanda): $($lista.Count) envios desde el $Desde. Aprobada para publicar: $([bool]$Aprobada)"
