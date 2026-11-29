# Datos-PROYECTO-BIMESTRE-1-7C
## Seguridad vial en Chicago – Grafo de conocimiento

Práctica bimestral · **Explotación de datos en ecosistemas heterogéneos** · UTPL
Entrega actual: **1C – Construcción e implementación del grafo de conocimiento** (acumula 1A y 1B)

> Integrantes: Santiago Matute, Steven Vega, Andres Cuenca
> Docente: Ángel Eduardo Encalada

---

## 1. Descripción

Proyecto de ciudades inteligentes que analiza los **accidentes de tránsito de Chicago** y las **personas involucradas**
para responder dónde, cuándo y cómo ocurren los siniestros y quiénes resultan lesionados.
Los datos provienen del Portal de Datos Abiertos de la Ciudad de Chicago, se modelan con un MER y un esquema RDF que
reutiliza vocabularios abiertos (DBpedia Ontology, FOAF, Dublin Core, SKOS y GeoSPARQL), se transforman a tripletas
RDF y se implementan como grafo de conocimiento en **GraphDB**.

## 2. Estructura del repositorio

```
Datos-PROYECTO-BIMESTRE-1-7C/
├── README.md                                ← guía del repositorio (este archivo)
├── Archivos de datos obtenidos/
│   ├── originales/
│   │   ├── README.md                        ← enlaces de descarga y carpeta de Drive con los CSV completos
│   │   ├── crashes_original_muestra.csv     ← 200 filas, 49 columnas originales
│   │   └── people_original_muestra.csv      ← 200 filas, 29 columnas originales
│   ├── procesados/
│   │   ├── crashes_limpio.zip               ← 318 383 accidentes (salida del ETL)
│   │   ├── people_limpio.zip                ← 599 999 personas   (salida del ETL)
│   │   ├── crashes_people_unido.zip         ← persona + datos de su accidente (599 999 filas) → entrada de 1C
│   │   └── calidad_etl.csv                  ← métricas de calidad: nulos, duplicados y filas por etapa
│   └── muestras/
│       ├── crashes_muestra.csv              ← 1 000 filas del CSV limpio (se ve directo en GitHub)
│       └── people_muestra.csv               ← 1 000 filas del CSV limpio
├── Modelos/
│   ├── mer_chicago.png                      ← diagrama del modelo entidad-relación
│   └── esquema_rdf.png                      ← diagrama del esquema RDF
├── Archivo Turtle/
│   ├── esquema_vialchicago.ttl              ← ESQUEMA SEMÁNTICO (clases y propiedades)
│   ├── instancias_vialchicago.zip           ← INSTANCIAS: instancias_vialchicago.ttl (320,73 MB, 7 666 072 tripletas)
│   ├── catalogos.ttl                        ← valores SKOS de los catálogos (impacto, tipo de usuario, lesión)
│   └── ejemplo_instancias.ttl               ← 1 accidente + 2 personas, solo ilustrativo (1B)
├── Scripts/
│   ├── etl_chicago.R                        ← limpieza, filtrado y muestreo (1B)
│   ├── generar_catalogos.py                 ← genera catalogos.ttl y ejemplo_instancias.ttl (1B)
│   └── transformar_a_rdf.R                  ← transformación de los datos a RDF/Turtle (1C)
└── Evidencias GraphDB/
    ├── README.md                            ← descripción de cada captura
    └── 01_… 19_….jpeg                       ← implementación y exploración del grafo en GraphDB
```

> Los archivos grandes van comprimidos en `.zip` porque GitHub no acepta archivos de más de 100 MB
> (`people_limpio.csv` pesa 105 MB, la unión 153 MB y el Turtle de instancias 321 MB). Los CSV originales completos
> (~700 MB y ~830 MB) están en
> [Google Drive](https://drive.google.com/drive/folders/1FU8YSVvBafAudHL5fMt_gFuzPCuM_T7V?usp=sharing).

## 3. Fuentes de datos

| Fuente | Responsable | Enlace | Formato | Registros originales | Registros usados |
|---|---|---|---|---|---|
| Traffic Crashes – Crashes | City of Chicago / Chicago Police Department | https://data.cityofchicago.org/d/85ca-t3if | CSV (también JSON, GeoJSON, XML) | 1 112 728 | 318 383 |
| Traffic Crashes – People | City of Chicago / Chicago Police Department | https://data.cityofchicago.org/d/u6pd-qa9d | CSV (también JSON, XML) | 2 441 932 | 599 999 |

Las dos fuentes se relacionan por **`CRASH_RECORD_ID`** (un accidente → una o más personas).
Obtención: descarga directa desde el portal (*Export → CSV*) el 12/11/2026.

## 4. Cómo reproducir

1. Descargar los dos CSV completos (ver [`Archivos de datos obtenidos/originales/README.md`](Archivos%20de%20datos%20obtenidos/originales/README.md)).
2. Ejecutar el ETL en R (1B):
   ```r
   install.packages(c("data.table", "lubridate"))
   source("Scripts/etl_chicago.R")   # ajustar RUTA_CRASHES, RUTA_PEOPLE y SALIDA al inicio del script
   ```
3. (Opcional) Regenerar los catálogos RDF (Python 3 + `pandas`):
   ```bash
   python Scripts/generar_catalogos.py crashes_limpio.csv people_limpio.csv "Archivo Turtle"
   ```
4. Transformar a RDF (1C): descomprimir `crashes_people_unido.zip`, ajustar la carpeta de trabajo al inicio de
   `Scripts/transformar_a_rdf.R` y ejecutarlo:
   ```r
   install.packages("data.table")
   source("Scripts/transformar_a_rdf.R")   # genera instancias_vialchicago.ttl y resumen_transformacion.txt
   ```
5. Cargar en GraphDB (ver sección 6).

### Reglas del ETL (1B)
- Solo las columnas del modelo: 7 de Crashes y 6 de People.
- Sin duplicados por clave y sin nulos en esas columnas.
- Coordenadas fuera de Chicago (lat 41.6–42.1, lon −87.95 a −87.5) o en 0 se tratan como nulas.
- `BEAT_OF_OCCURRENCE` normalizado a 4 dígitos; edades fuera de 0–110 y sexo distinto de M/F/X se tratan como nulos.
- Solo registros relacionados: toda persona tiene su accidente y todo accidente al menos una persona.
- Muestra: accidentes **más recientes** con **todas** sus personas, hasta 600 000 personas (19/05/2023 – 12/11/2026).

## 5. Modelo de conocimiento (resumen)

**MER** – Entidades: `ACCIDENTE`, `PERSONA`, `ZONA_POLICIAL`, `TIPO_PRIMER_IMPACTO`, `TIPO_USUARIO`, `CLASIFICACION_LESION`.
Un accidente *involucra* (1,N) personas, ocurre en (1,1) zona policial y tiene (1,1) tipo de primer impacto.

**Esquema RDF** – espacio de nombres propio `vial: <http://example.org/vialchicago#>`.

| Vocabulario | Prefijo | Namespace | Términos reutilizados |
|---|---|---|---|
| Dublin Core Terms | `dcterms:` | `http://purl.org/dc/terms/` | `identifier`, `date` |
| FOAF | `foaf:` | `http://xmlns.com/foaf/0.1/` | `Person`, `age`, `gender` |
| SKOS | `skos:` | `http://www.w3.org/2004/02/skos/core#` | `Concept`, `ConceptScheme`, `prefLabel`, `inScheme` |
| GeoSPARQL | `geo:` | `http://www.opengis.net/ont/geosparql#` | `Feature`, `Geometry`, `hasGeometry`, `asWKT`, `wktLiteral` |
| DBpedia Ontology | `dbo:` | `http://dbpedia.org/ontology/` | `Event` |

## 6. Grafo de conocimiento (1C)

**Transformación** (`Scripts/transformar_a_rdf.R`): 599 999 filas leídas, 0 con valores faltantes, 0 duplicadas y
0 inválidas tras el ETL.

| Recurso | Cantidad |
|---|---|
| `vial:Accidente` | 318 383 |
| `vial:Persona` | 599 999 |
| `geo:Geometry` | 318 383 |
| `vial:ZonaPolicial` | 273 |
| `vial:TipoPrimerImpacto` / `vial:TipoUsuario` / `vial:ClasificacionLesion` | 18 / 6 / 5 |
| **Tripletas de instancias** | **7 666 072** |

URIs: `http://example.org/vialchicago/{accidente|persona|zona|geometria|tipo-usuario|lesion|primer-impacto}/{id}`.

**Implementación en GraphDB** (repositorio `ProyectoBimestrePrueva`):
1. *Setup → Repositories → Create new repository* (GraphDB Repository, ruleset por defecto).
2. Descomprimir `Archivo Turtle/instancias_vialchicago.zip`.
3. *Import → Upload RDF files*: `instancias_vialchicago.ttl` (7 666 072 sentencias, ~5 min) y
   `esquema_vialchicago.ttl` (100 sentencias), en el contexto por defecto.
4. Comprobar con SPARQL: `SELECT (COUNT(*) AS ?n) FROM <http://www.ontotext.com/explicit> WHERE { ?s ?p ?o }`
   → 7 666 172 tripletas explícitas (instancias + esquema).

Las capturas de la implementación y exploración están en [`Evidencias GraphDB/`](Evidencias%20GraphDB/).

## 7. Enlaces directos (para el informe)

- Datos obtenidos: https://github.com/Steven2610/Datos-PROYECTO-BIMESTRE-1-7C/tree/main/Archivos%20de%20datos%20obtenidos
- Diagramas MER y RDF: https://github.com/Steven2610/Datos-PROYECTO-BIMESTRE-1-7C/tree/main/Modelos
- Archivos Turtle (esquema e instancias): https://github.com/Steven2610/Datos-PROYECTO-BIMESTRE-1-7C/tree/main/Archivo%20Turtle
- Scripts (ETL y transformación a RDF): https://github.com/Steven2610/Datos-PROYECTO-BIMESTRE-1-7C/tree/main/Scripts
- Evidencias GraphDB: https://github.com/Steven2610/Datos-PROYECTO-BIMESTRE-1-7C/tree/main/Evidencias%20GraphDB

## 8. Estado

- [x] 1A – Definición del problema, preguntas de competencia y fuentes
- [x] 1B – Obtención de datos, MER y esquema RDF
- [x] 1C – Transformación a tripletas e implementación del grafo en GraphDB
