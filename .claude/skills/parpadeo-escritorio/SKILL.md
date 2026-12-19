---
name: parpadeo-escritorio
description: Diagnostica y arregla el parpadeo (flicker) de Claude en el escritorio, sea la app de escritorio de Claude (Electron, Windows/macOS) o Claude Code en la terminal, y explica por qué vuelve tras un arreglo anterior. Úsala cuando el usuario diga que Claude parpadea, titila, hace flicker, "molesta a la vista", la pantalla se redibuja o se pone en blanco a ratos, o que el parpadeo "ha vuelto".
---

# Parpadeo de Claude en el escritorio

Primero se averigua QUÉ parpadea y POR QUÉ volvió. Sin eso, cualquier arreglo es a ciegas
y se vuelve a perder en la próxima actualización.

## Paso 0 — ¿Qué app es?

Pregunta (o mira) una sola cosa:

| Síntoma | Caso |
|---|---|
| Ventana de la app "Claude" (chat, pestaña Code, Cowork) parpadea, se pone negra/blanca o tiembla al hacer scroll | **A. App de escritorio (Electron)** |
| Claude Code en una terminal (Windows Terminal, conhost, VS Code, iTerm…) redibuja todo y "salta" | **B. Claude Code en terminal** |

Si no se puede preguntar, ejecuta el diagnóstico del caso A; responde también si es B.

## Caso A — App de escritorio (Electron)

Causa de fondo: el compositor por GPU de Chromium choca con el driver o la pantalla
(G-SYNC/FreeSync/VRR, HDR, frecuencias distintas entre monitores, MPO en NVIDIA/Intel).

### Primera prueba: cerrar del todo y abrir desde el acceso directo

Cerrar Claude también desde la bandeja del sistema (o matar `claude.exe` en el
Administrador de tareas) y abrirlo con el acceso directo. Caso real (19/12/2026): con eso
se arregló. Si funciona, es casi seguro una de estas dos cosas:

- **Se abrió por otro camino que no lleva el arreglo**: el inicio automático con Windows o
  el reinicio solo que hace la app tras actualizarse no usan los argumentos del acceso
  directo. Mira los argumentos del acceso directo en el diagnóstico (sección 3): si lleva
  banderas de GPU, ese es el arreglo de la otra vez, y la solución es quitar el inicio
  automático de Claude o crear el lanzador propio (paso 5).
- **El proceso de GPU de Chromium se quedó en mal estado** (tras suspender, cambiar de
  monitor o actualizar el driver). Si vuelve a pasar sin haberse actualizado la app, ve a
  los arreglos 1-3.

### Por qué el arreglo "se pierde" (lo más probable)

La app se actualiza sola y **cambia de ruta en cada versión**
(`%LOCALAPPDATA%\AnthropicClaude\app-X.Y.Z\claude.exe`, o una carpeta nueva en
`WindowsApps` si es MSIX). Todo arreglo atado a la ruta del `.exe` o al acceso directo
deja de aplicarse:

- Preferencia de GPU de Windows (Configuración > Pantalla > Gráficos) → apunta a la
  versión vieja.
- Perfil de programa en el Panel de control de NVIDIA / AMD Adrenalin → igual.
- `--disable-gpu` u otras banderas en el acceso directo → el actualizador lo regenera.

### Diagnóstico (Windows, PowerShell, sin admin)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\diagnostico-claude-desktop.ps1
```

El script (`scripts/diagnostico-claude-desktop.ps1`) lista: versión y ruta actual de
`claude.exe`, entradas de GPU que apuntan a rutas que ya no existen, banderas del acceso
directo, y si MPO está desactivado. Lee su salida y di cuál de las causas aplica.

### Arreglo que sobrevive a las actualizaciones (de menos a más invasivo)

1. **Desactivar MPO** (causa nº1 de parpadeo en Chromium/Electron con NVIDIA en Windows 10/11).
   Es de sistema y no depende de la ruta de Claude. Requiere admin y reinicio:
   ```powershell
   reg add "HKLM\SOFTWARE\Microsoft\Windows\Dwm" /v OverlayTestMode /t REG_DWORD /d 5 /f
   ```
   Para deshacerlo: `reg delete "HKLM\SOFTWARE\Microsoft\Windows\Dwm" /v OverlayTestMode /f`.
2. **VRR/G-SYNC**: en NVIDIA, G-SYNC solo para "pantalla completa" (no "ventana y pantalla
   completa"). En Windows: Configuración > Pantalla > Gráficos > desactivar
   "Frecuencia de actualización variable". Global, no depende de la ruta.
3. **HDR**: si está activo en el monitor donde va Claude, probar a quitarlo.
4. **Preferencia de GPU por app**: si se usa, el script la vuelve a crear para la ruta
   actual con `-Reparar`. Hay que repetirlo tras cada actualización (por eso va al final).
5. **Último recurso: lanzar sin GPU**, con un lanzador propio que busque la versión más
   nueva (el acceso directo de la app se reescribe; el tuyo no):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\diagnostico-claude-desktop.ps1 -CrearLanzador
   ```
   Crea en el escritorio "Claude (sin GPU).lnk", que ejecuta la versión más reciente con
   `--disable-gpu-compositing`. Más CPU y scroll algo peor, pero sin parpadeo.

macOS: casi siempre es ProMotion/monitor externo a otra frecuencia. Probar el monitor a
60 Hz fijo y quitar "Frecuencia de actualización: ProMotion" en el externo.

## Caso B — Claude Code en la terminal

En este repo el render está en `src/ink/`. Parpadea cuando hace un *full reset* de pantalla
(`fullResetSequence_CAUSES_FLICKER` en `src/ink/log-update.ts`: al redimensionar, o cuando
el contenido supera la altura y hay que repintar el scrollback), y se nota más si la
terminal no soporta salida sincronizada (DEC 2026, `isSynchronizedOutputSupported()` en
`src/ink/terminal.ts`).

### Por qué vuelve

- `CLAUDE_CODE_NO_FLICKER=1` se puso solo en una sesión (`$env:` / `export`) y no de forma
  persistente → se pierde al abrir otra terminal o tras reiniciar.
- Se abre Claude Code en **conhost** (la consola clásica) en vez de Windows Terminal:
  sin `WT_SESSION` no hay salida sincronizada.
- Dentro de **tmux** la salida sincronizada se desactiva a propósito.

### Arreglo persistente

1. Modo pantalla completa sin parpadeo, en `~/.claude/settings.json` (sobrevive a todo):
   ```json
   { "env": { "CLAUDE_CODE_NO_FLICKER": "1" } }
   ```
2. Usar Windows Terminal (o WezTerm, Ghostty, kitty, Alacritty, terminal de VS Code) y
   ponerla como terminal predeterminada de Windows.
3. Evitar tmux para Claude Code o aceptar algo de parpadeo ahí.

Comprobar: `claude` → si el modo está activo, la interfaz ocupa toda la ventana (pantalla
alternativa) y el scroll se hace dentro de Claude, no en la terminal.

## Al terminar

Guarda en memoria qué caso era, qué causa salió en el diagnóstico y qué arreglo se aplicó,
para que la próxima vez no haya que volver a empezar.
