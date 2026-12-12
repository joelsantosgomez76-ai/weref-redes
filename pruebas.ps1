# Pruebas sin internet: se sustituyen Instagram, X y GitHub por imitaciones.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
$publicar = Join-Path $PSScriptRoot 'publicar.ps1'
$fallos = 0
function Comprueba($que, $condicion){ if($condicion){ Write-Host "  bien: $que" } else { Write-Host "  MAL:  $que"; $script:fallos++ } }

$env:IG_TOKEN = 'falso'; $env:X_CLIENT_ID = 'falso'; $env:X_CLIENT_SECRET = 'falso'; $env:X_REFRESH_TOKEN = 'falso'
$env:IMAGES_BASE = 'https://ejemplo.invalid/'
$env:REDES = 'instagram,x'

function Nuevo-Caso($aprobada){
  $d = Join-Path $env:TEMP ('weref-prueba-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force (Join-Path $d 'media') | Out-Null
  [IO.File]::WriteAllBytes((Join-Path $d 'media\a.jpg'), [byte[]](1,2,3))
  $p = @(
    @{ id='t/ig'; tanda='t'; red='instagram'; tipo='publicacion'; hora='2026-12-20 10:00'; imagenes=@('media/a.jpg','media/a.jpg'); texto='Pregunta'; depende_de=$null },
    @{ id='t/h1'; tanda='t'; red='instagram'; tipo='historia'; hora='2026-12-20 10:00'; imagenes=@('media/a.jpg'); texto=''; depende_de=$null },
    @{ id='t/h2'; tanda='t'; red='instagram'; tipo='historia'; hora='2026-12-20 10:00'; imagenes=@('media/a.jpg'); texto=''; depende_de='t/h1' },
    @{ id='t/xp'; tanda='t'; red='x'; tipo='post'; hora='2026-12-20 10:00'; imagenes=@('media/a.jpg'); texto='Pregunta'; depende_de=$null },
    @{ id='t/xr'; tanda='t'; red='x'; tipo='post'; hora='2026-12-20 14:00'; imagenes=@('media/a.jpg'); texto='Respuesta'; depende_de='t/xp' }
  )
  $cal = @{ tandas = @{ t = @{ aprobada = $aprobada } }; publicaciones = $p }
  [IO.File]::WriteAllText((Join-Path $d 'calendario.json'), ($cal | ConvertTo-Json -Depth 6), $utf8)
  return $d
}

function Imitar($fallarEn){
  $global:llamadas = New-Object Collections.ArrayList
  $global:secretos = @{}
  $global:fallarEn = $fallarEn
  $global:n = 0
  $global:cuentaIg = 'weref_es'
  $global:Simulacro = @{
    Http = {
      param($metodo, $url, $cuerpo)
      $marca = "$metodo $url"
      if($cuerpo -and $cuerpo.media_type -eq 'STORIES'){ $marca += ' STORIES' }
      [void]$global:llamadas.Add($marca)
      if($global:fallarEn -and $marca -like $global:fallarEn){ throw 'fallo simulado' }
      $global:n++
      if($url -like '*assigned_instagram_accounts*'){ return [pscustomobject]@{ data = @([pscustomobject]@{ id = '999'; username = $global:cuentaIg }) } }
      if($url -like '*status_code*'){ return [pscustomobject]@{ status_code = 'FINISHED' } }
      if($url -like '*oauth2/token'){ return [pscustomobject]@{ access_token = 'acceso'; refresh_token = 'permiso-nuevo' } }
      if($url -like 'https://api.x.com/*'){ return [pscustomobject]@{ data = [pscustomobject]@{ id = "x$($global:n)" } } }
      return [pscustomobject]@{ id = "ig$($global:n)" }
    }
    Secreto = { param($nombre, $valor) $global:secretos[$nombre] = $valor }
  }
}
function Correr($dir, $ahora, [switch]$Ensayo){
  if($Ensayo){ & $publicar -Raiz $dir -Ahora $ahora | Out-Null }
  else { & $publicar -Raiz $dir -Ahora $ahora -Publicar | Out-Null }
  $script:codigo = $LASTEXITCODE
}
function Estado($dir){ $f = Join-Path $dir 'estado.json'; if(Test-Path $f){ return [IO.File]::ReadAllText($f, $utf8) | ConvertFrom-Json } }
function Cuantas($patron){ @($global:llamadas | Where-Object { $_ -like $patron }).Count }

Write-Host '1. Tanda sin aprobar'
$d = Nuevo-Caso $false; Imitar $null; Correr $d '2026-12-20 10:05'
Comprueba 'no llama a ninguna red' ($global:llamadas.Count -eq 0)

Write-Host '2. Ensayo'
$d = Nuevo-Caso $true; Imitar $null; Correr $d '2026-12-20 10:05' -Ensayo
Comprueba 'no llama a ninguna red ni guarda nada' ($global:llamadas.Count -eq 0 -and -not (Test-Path (Join-Path $d 'estado.json')))

Write-Host '3. Antes de hora'
Imitar $null; Correr $d '2026-12-20 09:59'
Comprueba 'no publica' ((Cuantas '*media_publish*') + (Cuantas '*/tweets*') -eq 0)

Write-Host '4. A su hora'
Imitar $null; Correr $d '2026-12-20 10:05'
$e = Estado $d
Comprueba 'salen carrusel, dos historias y la pregunta de X' ($e.'t/ig'.estado -eq 'publicado' -and $e.'t/h1'.estado -eq 'publicado' -and $e.'t/h2'.estado -eq 'publicado' -and $e.'t/xp'.estado -eq 'publicado')
Comprueba 'Instagram: 3 envios, historias marcadas como historia' ((Cuantas '*media_publish*') -eq 3 -and (Cuantas '* STORIES') -eq 2)
Comprueba 'la respuesta de X espera a las 14:00' ((Cuantas 'Post */2/tweets') -eq 1)
Comprueba 'el permiso nuevo de X se guarda una vez' ($global:secretos['X_REFRESH_TOKEN'] -eq 'permiso-nuevo' -and (Cuantas '*oauth2/token') -eq 1)
Comprueba 'termina sin errores' ($codigo -eq 0)

Write-Host '5. Segunda vuelta'
Imitar $null; Correr $d '2026-12-20 10:20'
Comprueba 'no repite nada' ((Cuantas '*media_publish*') + (Cuantas '*/tweets*') -eq 0)
Imitar $null; Correr $d '2026-12-20 14:07'
Comprueba 'a las 14:00 sale la respuesta' ((Estado $d).'t/xr'.estado -eq 'publicado')

Write-Host '6. Falla el envio final'
$d = Nuevo-Caso $true; Imitar 'Post */2/tweets'; Correr $d '2026-12-20 10:05'
Comprueba 'queda como dudoso y avisa' ((Estado $d).'t/xp'.estado -eq 'dudoso' -and $codigo -eq 1)
Imitar $null; Correr $d '2026-12-20 14:07'
Comprueba 'no lo reintenta y anula la respuesta' ((Cuantas 'Post */2/tweets') -eq 0 -and (Estado $d).'t/xr'.estado -eq 'anulado')

Write-Host '7. Falla la preparacion'
$d = Nuevo-Caso $true; Imitar 'Post */999/media STORIES'; Correr $d '2026-12-20 10:05'
Comprueba 'no se marca y la segunda historia espera' (-not (Estado $d).'t/h1' -and -not (Estado $d).'t/h2' -and $codigo -eq 1)
Imitar $null; Correr $d '2026-12-20 10:22'
Comprueba 'se reintenta y salen las dos' ((Estado $d).'t/h1'.estado -eq 'publicado' -and (Estado $d).'t/h2'.estado -eq 'publicado')

Write-Host '8. Demasiado tarde'
$d = Nuevo-Caso $true; Imitar $null; Correr $d '2026-12-21 10:05'
Comprueba 'no publica y lo marca caducado' ((Cuantas '*media_publish*') + (Cuantas '*/tweets*') -eq 0 -and (Estado $d).'t/ig'.estado -eq 'caducado')

Write-Host '9. Corte a mitad de envio'
$d = Nuevo-Caso $true
[IO.File]::WriteAllText((Join-Path $d 'estado.json'), '{"t/ig":{"estado":"enviando","cuando":"2026-12-20 10:00"}}', $utf8)
Imitar $null; Correr $d '2026-12-20 10:20'
Comprueba 'lo deja como dudoso, sin reenviar' ((Estado $d).'t/ig'.estado -eq 'dudoso' -and (Cuantas '*is_carousel*') -eq 0 -and $codigo -eq 1)

Write-Host '10. El permiso es de otra cuenta de Instagram'
$d = Nuevo-Caso $true; Imitar $null; $global:cuentaIg = 'otra_cuenta'; Correr $d '2026-12-20 10:05'
Comprueba 'no publica nada en Instagram y avisa' ((Cuantas '*media_publish*') -eq 0 -and (Cuantas '*/media') -eq 0 -and $codigo -eq 1)

Write-Host '11. Solo Instagram (X apagado)'
$env:REDES = ''
$d = Nuevo-Caso $true; Imitar $null; Correr $d '2026-12-20 15:00'
Comprueba 'sale Instagram, no toca X y no da errores' ((Cuantas '*media_publish*') -eq 3 -and (Cuantas '*api.x.com*') -eq 0 -and -not (Estado $d).'t/xp' -and $codigo -eq 0)

Write-Host '12. Prueba de claves'
$env:REDES = 'instagram,x'
$d = Nuevo-Caso $true; Imitar $null; & $publicar -Raiz $d -Probar | Out-Null; $codigo = $LASTEXITCODE
Comprueba 'entra en X y en Instagram sin publicar ni apuntar nada' ((Cuantas '*oauth2/token') -eq 1 -and (Cuantas '*assigned_instagram_accounts*') -eq 1 -and $global:llamadas.Count -eq 2 -and -not (Test-Path (Join-Path $d 'estado.json')) -and $codigo -eq 0)
Comprueba 'guarda el permiso nuevo de X' ($global:secretos['X_REFRESH_TOKEN'] -eq 'permiso-nuevo')
Imitar 'Post */oauth2/token'; & $publicar -Raiz $d -Probar | Out-Null
Comprueba 'si X rechaza las claves, avisa' ($LASTEXITCODE -eq 1 -and -not $global:secretos['X_REFRESH_TOKEN'])

$global:Simulacro = $null
if($fallos){ Write-Host "$fallos comprobacion/es MAL"; exit 1 }
Write-Host 'Todas las pruebas bien'
