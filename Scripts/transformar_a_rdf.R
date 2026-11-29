
# =====================================================================
# transformar_a_rdf.R
# Transforma crashes_people_unido.csv en instancias RDF (Turtle)
# segun el esquema esquema_vialchicago.ttl (vial:)
#
# Entrada : crashes_people_unido.csv  (una fila por persona + datos del accidente)
# Salida  : instancias_vialchicago.ttl
#           resumen_transformacion.txt
# Paquete : data.table  ->  install.packages("data.table")
# =====================================================================
# Ajustar a la carpeta que contiene crashes_people_unido.csv (descomprimir el .zip de
# "Archivos de datos obtenidos/procesados"):
# setwd("ruta/a/la/carpeta")

library(data.table)

# ---------------------------------------------------------------------
# 1. PARAMETROS (lo unico que hay que tocar para cambiar el tamano)
# ---------------------------------------------------------------------
ARCHIVO_ENTRADA      <- "crashes_people_unido.csv"
ARCHIVO_SALIDA       <- "instancias_vialchicago.ttl"
ARCHIVO_RESUMEN      <- "resumen_transformacion.txt"

MAX_ACCIDENTES       <- 500000       # numero de accidentes a transformar (NA = todos)
METODO_MUESTRA       <- "recientes"  # "recientes" o "aleatoria"
SEMILLA              <- 2026         # solo se usa si METODO_MUESTRA = "aleatoria"

LONG_ID_ACCIDENTE    <- 16           # caracteres del CRASH_RECORD_ID usados en el URI (NA = completo)
INCLUIR_PARTICIPA_EN <- TRUE         # TRUE: escribe tambien vial:participaEn (inversa de involucraPersona)

# ---------------------------------------------------------------------
# 2. LECTURA
# ---------------------------------------------------------------------
cols <- c("CRASH_RECORD_ID", "PERSON_ID", "PERSON_TYPE", "AGE", "SEX",
          "INJURY_CLASSIFICATION", "CRASH_DATE", "BEAT_OF_OCCURRENCE",
          "LATITUDE", "LONGITUDE", "STREET_NAME", "FIRST_CRASH_TYPE")

dt <- fread(ARCHIVO_ENTRADA, colClasses = "character",
            na.strings = c("", "NA"), encoding = "UTF-8")
faltan <- setdiff(cols, names(dt))
if (length(faltan) > 0) stop("Faltan columnas en el CSV: ", paste(faltan, collapse = ", "))
dt <- dt[, cols, with = FALSE]
dt[, (cols) := lapply(.SD, trimws), .SDcols = cols]

n_leidas <- nrow(dt)

# ---------------------------------------------------------------------
# 3. REVISION Y PREPARACION DE LOS DATOS
# ---------------------------------------------------------------------
# 3.1 Valores faltantes
dt <- dt[complete.cases(dt)]
n_nulos <- n_leidas - nrow(dt)

# 3.2 Duplicados (PERSON_ID es la clave de la persona)
n_antes <- nrow(dt)
dt <- unique(dt, by = "PERSON_ID")
n_dup <- n_antes - nrow(dt)

# 3.3 Valores inconsistentes
edad <- suppressWarnings(as.integer(dt$AGE))
lat  <- suppressWarnings(as.numeric(dt$LATITUDE))
lon  <- suppressWarnings(as.numeric(dt$LONGITUDE))
valido <- !is.na(edad) & edad >= 0 & edad <= 110 &
  !is.na(lat) & !is.na(lon) &
  lat > 41.6 & lat < 42.1 & lon > -88.0 & lon < -87.5 &
  dt$SEX %in% c("M", "F", "X") &
  grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", dt$CRASH_DATE)
n_invalidos <- sum(!valido)
dt <- dt[valido]

# 3.4 Muestra: N accidentes completos (con todas sus personas)
acc_ids <- unique(dt[, .(CRASH_RECORD_ID, CRASH_DATE)], by = "CRASH_RECORD_ID")
n_acc_disponibles <- nrow(acc_ids)
if (!is.na(MAX_ACCIDENTES) && n_acc_disponibles > MAX_ACCIDENTES) {
  if (METODO_MUESTRA == "recientes") {
    setorderv(acc_ids, c("CRASH_DATE", "CRASH_RECORD_ID"), order = c(-1L, 1L))
    elegidos <- acc_ids$CRASH_RECORD_ID[seq_len(MAX_ACCIDENTES)]
  } else if (METODO_MUESTRA == "aleatoria") {
    set.seed(SEMILLA)
    elegidos <- sample(acc_ids$CRASH_RECORD_ID, MAX_ACCIDENTES)
  } else {
    stop("METODO_MUESTRA debe ser 'recientes' o 'aleatoria'")
  }
  dt <- dt[CRASH_RECORD_ID %in% elegidos]
}

# ---------------------------------------------------------------------
# 4. IDENTIFICADORES (URIs)
# ---------------------------------------------------------------------
slug <- function(x) gsub("^_+|_+$", "", gsub("[^A-Za-z0-9]+", "_", x))

# literal de texto con escape de \ y "
lit <- function(x) {
  x <- gsub("[\r\n\t]+", " ", x)
  x <- gsub("\\\\", "\\\\\\\\", x)
  x <- gsub("\"", "\\\\\"", x)
  paste0("\"", x, "\"")
}

id_acc <- function(x) if (is.na(LONG_ID_ACCIDENTE)) x else substr(x, 1, LONG_ID_ACCIDENTE)

dt[, acc_id := id_acc(CRASH_RECORD_ID)]
dt[, per_id := gsub("[^A-Za-z0-9_-]", "_", PERSON_ID)]
dt[, tus    := slug(PERSON_TYPE)]
dt[, les    := slug(INJURY_CLASSIFICATION)]
dt[, imp    := slug(FIRST_CRASH_TYPE)]

# comprobaciones: los identificadores recortados no deben colisionar
if (uniqueN(dt$acc_id) != uniqueN(dt$CRASH_RECORD_ID))
  stop("Colision de URIs de accidente: aumente LONG_ID_ACCIDENTE")
if (uniqueN(dt$per_id) != uniqueN(dt$PERSON_ID))
  stop("Colision de URIs de persona")
for (par in list(c("PERSON_TYPE", "tus"), c("INJURY_CLASSIFICATION", "les"), c("FIRST_CRASH_TYPE", "imp"))) {
  if (uniqueN(dt[[par[1]]]) != uniqueN(dt[[par[2]]]))
    stop("Colision de URIs en el catalogo ", par[1])
}

# ---------------------------------------------------------------------
# 5. TABLAS DE RECURSOS
# ---------------------------------------------------------------------
acc <- unique(dt[, .(acc_id, CRASH_RECORD_ID, CRASH_DATE, BEAT_OF_OCCURRENCE,
                     LATITUDE, LONGITUDE, STREET_NAME, imp)], by = "acc_id")

inv_tab <- dt[, .(inv = paste0("    vial:involucraPersona per:", per_id, collapse = " ;\n")),
              by = acc_id]
acc[, inv := inv_tab$inv[match(acc_id, inv_tab$acc_id)]]

n_acc <- nrow(acc)
n_per <- nrow(dt)

# ---------------------------------------------------------------------
# 6. BLOQUES TURTLE
# ---------------------------------------------------------------------
cabecera <- paste0(
  "# Instancias del grafo de conocimiento de movilidad y seguridad vial de Chicago\n",
  "# Generado con transformar_a_rdf.R a partir de crashes_people_unido.csv\n",
  "# Esquema: esquema_vialchicago.ttl\n\n",
  "@prefix vial:    <http://example.org/vialchicago#> .\n",
  "@prefix acc:     <http://example.org/vialchicago/accidente/> .\n",
  "@prefix per:     <http://example.org/vialchicago/persona/> .\n",
  "@prefix zon:     <http://example.org/vialchicago/zona/> .\n",
  "@prefix geom:    <http://example.org/vialchicago/geometria/> .\n",
  "@prefix tus:     <http://example.org/vialchicago/tipo-usuario/> .\n",
  "@prefix les:     <http://example.org/vialchicago/lesion/> .\n",
  "@prefix imp:     <http://example.org/vialchicago/primer-impacto/> .\n",
  "@prefix xsd:     <http://www.w3.org/2001/XMLSchema#> .\n",
  "@prefix foaf:    <http://xmlns.com/foaf/0.1/> .\n",
  "@prefix dcterms: <http://purl.org/dc/terms/> .\n",
  "@prefix skos:    <http://www.w3.org/2004/02/skos/core#> .\n",
  "@prefix geo:     <http://www.opengis.net/ont/geosparql#> .\n\n")

# zonas policiales
zonas <- sort(unique(dt$BEAT_OF_OCCURRENCE))
bloque_zonas <- paste0("zon:", zonas, " a vial:ZonaPolicial ;\n",
                       "    dcterms:identifier ", lit(zonas), " .\n")

# catalogos (conceptos SKOS)
catalogo <- function(valores, prefijo, clase, esquema) {
  v <- sort(unique(valores))
  paste0(prefijo, ":", slug(v), " a ", clase, " ;\n",
         "    skos:prefLabel ", lit(v), " ;\n",
         "    skos:inScheme ", esquema, " .\n")
}
bloque_tus <- catalogo(dt$PERSON_TYPE,           "tus", "vial:TipoUsuario",          "vial:EsquemaTipoUsuario")
bloque_les <- catalogo(dt$INJURY_CLASSIFICATION, "les", "vial:ClasificacionLesion",  "vial:EsquemaClasificacionLesion")
bloque_imp <- catalogo(dt$FIRST_CRASH_TYPE,      "imp", "vial:TipoPrimerImpacto",    "vial:EsquemaTipoPrimerImpacto")

# accidentes
bloque_acc <- acc[, paste0(
  "acc:", acc_id, " a vial:Accidente ;\n",
  "    dcterms:identifier ", lit(CRASH_RECORD_ID), " ;\n",
  "    dcterms:date \"", CRASH_DATE, "\"^^xsd:dateTime ;\n",
  "    vial:nombreCalle ", lit(STREET_NAME), " ;\n",
  "    vial:ocurreEnZona zon:", BEAT_OF_OCCURRENCE, " ;\n",
  "    vial:tipoPrimerImpacto imp:", imp, " ;\n",
  "    geo:hasGeometry geom:", acc_id, " ;\n",
  inv, " .\n")]

# geometrias (WKT: POINT(longitud latitud))
bloque_geom <- acc[, paste0(
  "geom:", acc_id, " a geo:Geometry ;\n",
  "    geo:asWKT \"POINT(", LONGITUDE, " ", LATITUDE, ")\"^^geo:wktLiteral .\n")]

# personas
cola_persona <- if (INCLUIR_PARTICIPA_EN) paste0(" ;\n    vial:participaEn acc:", dt$acc_id, " .\n") else " .\n"
bloque_per <- paste0(
  "per:", dt$per_id, " a vial:Persona ;\n",
  "    dcterms:identifier ", lit(dt$PERSON_ID), " ;\n",
  "    foaf:age ", as.integer(dt$AGE), " ;\n",
  "    foaf:gender ", lit(dt$SEX), " ;\n",
  "    vial:tipoUsuario tus:", dt$tus, " ;\n",
  "    vial:clasificacionLesion les:", dt$les, cola_persona)

# ---------------------------------------------------------------------
# 7. ESCRITURA DEL ARCHIVO (UTF-8)
# ---------------------------------------------------------------------
con <- file(ARCHIVO_SALIDA, open = "wb")
w <- function(x) writeLines(enc2utf8(x), con, sep = "", useBytes = TRUE)
w(cabecera)
w("# --- Zonas policiales ---\n");        w(bloque_zonas)
w("\n# --- Catalogo: tipos de usuario ---\n");           w(bloque_tus)
w("\n# --- Catalogo: clasificaciones de lesion ---\n");  w(bloque_les)
w("\n# --- Catalogo: tipos de primer impacto ---\n");    w(bloque_imp)
w("\n# --- Accidentes ---\n");              w(bloque_acc)
w("\n# --- Geometrias ---\n");              w(bloque_geom)
w("\n# --- Personas ---\n");                w(bloque_per)
close(con)

# ---------------------------------------------------------------------
# 8. CONTEO DE TRIPLETAS
# ---------------------------------------------------------------------
n_zon <- length(zonas)
n_cat <- length(bloque_tus) + length(bloque_les) + length(bloque_imp)
por_persona <- if (INCLUIR_PARTICIPA_EN) 7L else 6L
tripletas_formula <- 7L * n_acc + n_per +      # accidentes (7 fijas + una involucraPersona por persona)
  2L * n_acc +              # geometrias
  por_persona * n_per +     # personas
  2L * n_zon +              # zonas
  3L * n_cat                # conceptos de catalogo

# verificacion independiente: cada linea de datos contiene exactamente una tripleta
L <- readLines(ARCHIVO_SALIDA, encoding = "UTF-8", warn = FALSE)
L <- L[!grepl("^(@prefix|#)", L) & nzchar(L)]
tripletas_archivo <- sum(grepl("[;.]$", L))

if (tripletas_formula != tripletas_archivo)
  warning("El conteo por formula (", tripletas_formula, ") no coincide con el del archivo (", tripletas_archivo, ")")

# ---------------------------------------------------------------------
# 9. RESUMEN
# ---------------------------------------------------------------------
tam_mb <- round(file.size(ARCHIVO_SALIDA) / 1024^2, 1)
resumen <- c(
  "RESUMEN DE LA TRANSFORMACION A RDF",
  paste0("Filas leidas del CSV:                 ", format(n_leidas, big.mark = " ")),
  paste0("Filas con valores faltantes:          ", n_nulos),
  paste0("Filas con PERSON_ID duplicado:        ", n_dup),
  paste0("Filas con valores invalidos:          ", n_invalidos),
  paste0("Accidentes disponibles tras limpiar:  ", format(n_acc_disponibles, big.mark = " ")),
  paste0("Metodo de muestra:                    ", METODO_MUESTRA, " (", ifelse(is.na(MAX_ACCIDENTES), "todos", MAX_ACCIDENTES), " accidentes)"),
  "",
  paste0("Accidentes transformados:             ", format(n_acc, big.mark = " ")),
  paste0("Personas transformadas:               ", format(n_per, big.mark = " ")),
  paste0("Zonas policiales:                     ", n_zon),
  paste0("Tipos de usuario:                     ", length(bloque_tus)),
  paste0("Clasificaciones de lesion:            ", length(bloque_les)),
  paste0("Tipos de primer impacto:              ", length(bloque_imp)),
  "",
  paste0("TRIPLETAS (por formula):              ", format(tripletas_formula, big.mark = " ")),
  paste0("TRIPLETAS (contadas en el archivo):   ", format(tripletas_archivo, big.mark = " ")),
  paste0("Tamano del archivo:                   ", tam_mb, " MB"),
  paste0("Archivo generado:                     ", ARCHIVO_SALIDA))
writeLines(resumen, ARCHIVO_RESUMEN)
cat(paste(resumen, collapse = "\n"), "\n")