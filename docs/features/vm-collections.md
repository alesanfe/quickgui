# VM collections — reorganización de la biblioteca de VMs

Estado implementado de la reorganización de máquinas (vista S-10 /
QG-032): agrupación por colecciones, favoritos, tags y filtros.
Última revisión: 2026-11-22 (añadidos S-10.4/S-10.5: drag&drop,
crear/renombrar/borrar colecciones).

## Modelo de datos

- **Store de tags**: preferencia `flutter.vmTags` — mapa JSON
  `{"vm-name": ["tag", ...]}` persistido por `VmTagsController`
  (`providers/vm_tags_providers.dart`).
- **Store de colecciones declaradas**: preferencia
  `flutter.vmCollections` — lista JSON de rutas declaradas vacías
  (creadas con "New collection" sin VMs todavía).
- **Convención de colección**: tag `<coleccion>:<etiqueta>` — el
  segmento antes del primer `:` nombra la colección
  (`domain/vm_grouping.dart`). Anidado por `/` en el prefijo:
  `a/b:x` → colección `a/b` (la UI indenta por profundidad y muestra
  solo la hoja). La etiqueta tras `:` es libre y sigue siendo un tag
  filtrable (`web:prod` y `web:staging` van a la colección `web`
  pero filtran distinto).
- **Tags reservados** (`_`-prefijados; nunca nombran colección):
  `_favorite` (estrella por fila + filtro), `_template` (plantilla,
  oculta en la lista).
- **catalog_tags** ≠ user tags: los del backend son read-only y se
  muestran como conjunto separado en los filter chips (UX-003).

## Operaciones

- **Edición de tags**: diálogo por VM y batch (multi-select) con
  **autocompletado en vivo** — sugiere sobre el último token
  separado por coma: tags existentes + formas `coleccion:vm` de cada
  colección conocida (declarada o derivada), tap para insertar
  (`manager_multi.dart::_tagEditDialog`).
- **Crear colección** (S-10.5): botón toolbar "Collection" → diálogo
  → `vmCollectionsProvider.declare()` — aparece como grupo vacío
  disponible como destino de drop.
- **Renombrar colección**: menú ⋮ del header → "Rename collection" →
  retag masivo `a:x` → `b:x` preservando etiquetas; descendientes
  (`a/sub:x` → `b/sub:x`) y declaradas también migran
  (`tagsForCollectionRename`, `VmTagsController.renameCollection`).
- **Borrar colección**: menú ⋮ → "Delete collection" (con
  confirmación) → VMs miembro quedan ungrouped, declaradas se
  eliminan (`tagsForCollectionDelete`).
- **Drag & drop** (S-10.4): cada fila/tile es `Draggable`; cada
  header de colección es `DragTarget`; al arrastrar aparece una zona
  "Drop here to ungroup" al final de la lista
  (`moveToCollection` → `tagsForCollectionMove` — reemplaza TODOS
  los tags de membresía, el renderer solo honra el primero).
  **Multi-arrastre**: si el VM arrastrado pertenece a la selección
  activa, se mueve toda la selección; el chip de arrastre muestra
  `vm (+N)`.
- **Colapsado**: estado por colección persistido en
  `prefCollapsedGroups`.
- **Batch por grupo**: start/stop/pause/resume masivo (menú ⋮) con
  arranque ordenado `group_delay=N` en `.conf` (S-10.3/LIFE-02).

## UI implementada

- Secciones por colección (`manager_list.dart`): encabezados
  `_VmGroupEntry` colapsables, indentación por profundidad `/`,
  sin-grupo siempre al final. Sin grupos → lista plana.
- Favorito: toggle estrella en cada fila (`manager_rows.dart`).
- Filtros: búsqueda texto (nombre + tags + guest_os), chips por tag
  (user + catalog), filtros de estado (favorite, new, running…).
- Modos: lista / cards / grid (tiles 220 px).

## CLI

`quickgui_cli groups` — lee `flutter.vmTags` + `flutter.vmCollections`
del store de prefs y cruza con las confs en disco (mismos grupos que
ve la app). `--format json` emite `{groups, tags}`.

## Relación con pools

Los pools (workingDirectory + dirs extra) son una dimensión
ORTOGONAL — colecciones por tag, pools por carpeta. Una colección
puede mezclar VMs de varios pools y viceversa.

## Estado

Feature completa — sin deuda conocida: creación/borrado/renombrado
masivo, drag & drop simple y multi-selección, anidado, persistencia
de colapso, filtros, favoritos, batch por grupo y paridad CLI.
`vista/matrix.md` S-10 marcado implementado.
