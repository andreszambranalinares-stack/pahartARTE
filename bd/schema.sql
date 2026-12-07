-- =============================================================================
-- pahartARTE: esquema de la base de datos (DDL)
-- MySQL 8.4 LTS.
-- 13 tablas, 17 claves foráneas. Motor InnoDB, juego de caracteres utf8mb4.
--
-- Cómo ejecutarlo: abrir el archivo en MySQL Workbench y pulsar el rayo
-- (o, en consola: mysql -u root -p < schema.sql). Se puede ejecutar varias
-- veces: empieza borrando la base de datos si ya existía.
--
-- Criterios del diseño
--   1. Sin datos repetidos (3FN): lo que se puede calcular con un JOIN no se
--      guarda dos veces. Por ejemplo, el comprador de una operación se obtiene
--      de su solicitud o de la puja más alta de su subasta.
--   2. Las reglas que solo dependen de una fila van en la base de datos
--      (CHECK, UNIQUE, NOT NULL). Las que necesitan consultar otras tablas
--      (p. ej. "el artista no puede pujar por su propia obra") las comprueba
--      la API dentro de una transacción.
--   3. El historial de dinero no se borra: las tablas de compraventa usan
--      ON DELETE RESTRICT. Una obra o una cuenta se retiran o suspenden, no se
--      eliminan. Solo se borran en cascada los datos que pertenecen a otro
--      (tokens, perfil, enlaces y archivos de una obra).
--   4. Fechas en UTC. Importes en euros con DECIMAL(10,2), nunca FLOAT.
--      Las fechas de subastas y pujas llevan milisegundos, DATETIME(3), para
--      decidir sin dudas si una puja llegó antes o después del cierre.
--   5. Seguridad: no se guarda ninguna contraseña ni token en claro, solo su
--      hash. Los datos de tarjeta los gestiona Stripe y nunca llegan aquí.
--   6. Los archivos (imágenes y vídeos) se guardan en Cloudinary, no en MySQL.
--      Aquí solo hay su dirección, su identificador y sus datos (formato,
--      tamaño, duración), unos pocos bytes por archivo.
--
-- TRAZABILIDAD
-- Cada regla lleva entre corchetes el subrequisito que cubre, por ejemplo
-- [RF-06.03]. Catálogo de subrequisitos (anteproyecto, apartado 3):
--
--   RF-01 Cuentas            .01 Registrarse con correo único y contraseña
--                            .02 Iniciar sesión        .03 Cerrar sesión
--                            .04 Recibir correo de confirmación
--                            .05 Confirmar la cuenta con el enlace
--                            .06 Pedir correo para restablecer la contraseña
--                            .07 Poner contraseña nueva con el enlace
--   RF-02 Perfiles           .01 Modificar el perfil de usuario
--                            .02 Activar el perfil de artista desde ajustes
--                            .03 Modificar la presentación del artista
--                            .04 Gestionar los enlaces públicos
--   RF-03 Consulta pública   .01 Ver perfiles de artista sin registrarse
--                            .02 Ver catálogo y fichas sin registrarse
--                            .03 Distinguir porfolio, venta y subasta
--   RF-04 Obras              .01 Publicar obra con imágenes, título y descripción
--                            .02 Modificar obra propia  .03 Retirar obra propia
--                            .04 Ofrecerla a precio fijo o en subasta
--                            .05 Añadir hasta dos vídeos de 30 s
--   RF-05 Solicitudes        .01 Solicitar la compra   .02 Consultar mis solicitudes
--                            .03 Aceptar o rechazar (artista)
--                            .04 Reservar la obra 24 h al aceptar
--   RF-06 Subastas           .01 Crear subasta con precio de salida y cierre
--                            .02 Consultar su evolución .03 Pujar
--                            .04 Cerrar automáticamente en la fecha indicada
--                            .05 Registrar ganador o ausencia de pujas
--                            .06 Consultar el resultado
--                            .07 Plazo de 24 h para que pague el ganador
--   RF-07 Pagos de prueba    .01 Pagar una compra aceptada
--                            .02 Pagar una obra adjudicada
--                            .03 Registrar el resultado confirmado por el servidor
--                            .04 Actualizar operación y obra según el pago
--   RF-08 Administración     .01 Consultar cuentas      .02 Suspender cuentas
--                            .03 Restablecer cuentas    .04 Consultar obras
--                            .05 Retirar obras que incumplen las normas
--   RNF-01 Seguridad   RNF-02 Accesibilidad   RNF-03 Rendimiento
--   RNF-04 Integridad  .01 Sin ventas duplicadas  .02 Un solo ganador por subasta
--                      .03 Ningún pago aplicado dos veces
-- =============================================================================

DROP DATABASE IF EXISTS pahartarte;
CREATE DATABASE pahartarte CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE pahartarte;
SET time_zone = '+00:00';


-- -----------------------------------------------------------------------------
-- 1. CUENTAS Y PERFILES                         [RF-01] [RF-02] [RF-08.01-03]
-- -----------------------------------------------------------------------------

-- Toda persona con cuenta. Ser artista es tener fila en perfiles_artista;
-- ser administrador es tener es_administrador = TRUE.
CREATE TABLE usuarios (
  id_usuario            INT           AUTO_INCREMENT PRIMARY KEY,
  email                 VARCHAR(255)  NOT NULL,
  password_hash         VARCHAR(255)  NOT NULL,
  nombre_publico        VARCHAR(100)  NOT NULL,
  foto_perfil_url       VARCHAR(500)  NULL,
  foto_perfil_public_id VARCHAR(255)  COLLATE utf8mb4_bin NULL,
  email_confirmado_en   DATETIME      NULL,
  estado_cuenta         ENUM('pendiente','activa','suspendida') NOT NULL DEFAULT 'pendiente',
  es_administrador      BOOLEAN       NOT NULL DEFAULT FALSE,
  creado_en             DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  actualizado_en        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  -- [RF-01.01] Correo único. La intercalación _ci hace que Ana@x.com y
  -- ana@x.com cuenten como el mismo correo.
  CONSTRAINT uq_usuarios_email UNIQUE (email),
  CONSTRAINT ck_usuarios_email CHECK (email LIKE '%_@_%._%'),
  -- [RNF-01] Un hash de bcrypt mide 60 caracteres: impide guardar una
  -- contraseña en claro.
  CONSTRAINT ck_usuarios_hash CHECK (CHAR_LENGTH(password_hash) >= 60),
  -- [RF-02.01]
  CONSTRAINT ck_usuarios_nombre CHECK (CHAR_LENGTH(TRIM(nombre_publico)) > 0),
  -- La foto está en Cloudinary: dirección y public_id van siempre juntos
  -- (el public_id sirve para borrar la foto antigua al cambiarla).
  CONSTRAINT ck_usuarios_foto CHECK (
    (foto_perfil_url IS NULL AND foto_perfil_public_id IS NULL) OR
    (foto_perfil_url IS NOT NULL AND foto_perfil_url LIKE 'https://%'
       AND foto_perfil_public_id IS NOT NULL)),
  -- [RF-01.05] Una cuenta solo puede estar activa si ha confirmado su correo.
  CONSTRAINT ck_usuarios_activa CHECK (estado_cuenta <> 'activa' OR email_confirmado_en IS NOT NULL)
) ENGINE = InnoDB;

-- [RF-01.04] [RF-01.05] [RF-01.06] [RF-01.07]
-- Enlaces de un solo uso que se envían por correo (Mailtrap en pruebas).
-- [RNF-01] Se guarda el hash SHA-256 del token, nunca el token: si alguien lee
-- la tabla no puede usar los enlaces.
CREATE TABLE tokens_cuenta (
  id_token    INT       AUTO_INCREMENT PRIMARY KEY,
  id_usuario  INT       NOT NULL,
  tipo        ENUM('confirmacion_email','recuperacion_password') NOT NULL,
  token_hash  CHAR(64)  NOT NULL,
  caduca_en   DATETIME  NOT NULL,
  usado_en    DATETIME  NULL,
  creado_en   DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT uq_tokens_hash UNIQUE (token_hash),
  CONSTRAINT ck_tokens_hash CHECK (CHAR_LENGTH(token_hash) = 64),
  CONSTRAINT ck_tokens_caducidad CHECK (caduca_en > creado_en),
  CONSTRAINT ck_tokens_uso CHECK (usado_en IS NULL OR usado_en >= creado_en),
  CONSTRAINT fk_tokens_usuario FOREIGN KEY (id_usuario)
    REFERENCES usuarios (id_usuario) ON DELETE CASCADE
) ENGINE = InnoDB;

-- [RF-02.02] [RF-02.03] Relación 1:1 con usuarios: la clave primaria es a la
-- vez clave foránea.
CREATE TABLE perfiles_artista (
  id_usuario        INT           PRIMARY KEY,
  nombre_artistico  VARCHAR(120)  NOT NULL,
  presentacion      TEXT          NULL,
  trayectoria       TEXT          NULL,
  vision_artistica  TEXT          NULL,
  creado_en         DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  actualizado_en    DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT uq_perfiles_nombre UNIQUE (nombre_artistico),
  CONSTRAINT ck_perfiles_nombre CHECK (CHAR_LENGTH(TRIM(nombre_artistico)) > 0),
  CONSTRAINT fk_perfiles_usuario FOREIGN KEY (id_usuario)
    REFERENCES usuarios (id_usuario) ON DELETE CASCADE
) ENGINE = InnoDB;

-- [RF-02.04]
CREATE TABLE enlaces_artista (
  id_enlace   INT           AUTO_INCREMENT PRIMARY KEY,
  id_artista  INT           NOT NULL,
  etiqueta    VARCHAR(60)   NOT NULL,
  url         VARCHAR(500)  NOT NULL,
  orden       SMALLINT      NOT NULL DEFAULT 1,
  CONSTRAINT uq_enlaces_orden UNIQUE (id_artista, orden),
  CONSTRAINT ck_enlaces_url CHECK (url LIKE 'https://%'),
  CONSTRAINT ck_enlaces_orden CHECK (orden >= 1),
  CONSTRAINT fk_enlaces_artista FOREIGN KEY (id_artista)
    REFERENCES perfiles_artista (id_usuario) ON DELETE CASCADE
) ENGINE = InnoDB;


-- -----------------------------------------------------------------------------
-- 2. OBRAS Y ARCHIVOS                                  [RF-03] [RF-04] [RF-08.04-05]
-- -----------------------------------------------------------------------------

CREATE TABLE obras (
  id_obra         INT            AUTO_INCREMENT PRIMARY KEY,
  id_artista      INT            NOT NULL,
  titulo          VARCHAR(200)   NOT NULL,
  descripcion     TEXT           NOT NULL,
  modalidad       ENUM('porfolio','venta','subasta') NOT NULL,
  estado_obra     ENUM('borrador','publicada','reservada','vendida','retirada') NOT NULL DEFAULT 'borrador',
  precio_fijo     DECIMAL(10,2)  NULL,
  publicada_en    DATETIME       NULL,
  creada_en       DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  actualizada_en  DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  -- [RF-04.01]
  CONSTRAINT ck_obras_titulo CHECK (CHAR_LENGTH(TRIM(titulo)) > 0),
  -- [RF-04.04] Solo las obras en venta tienen precio fijo, y siempre positivo.
  -- (En subasta el precio está en subastas.precio_salida.)
  -- Ojo: un CHECK que da NULL cuenta como cumplido, por eso se escribe
  -- IS NOT NULL de forma explícita (NULL > 0 no es falso, es NULL).
  CONSTRAINT ck_obras_precio CHECK (
    (modalidad = 'venta' AND precio_fijo IS NOT NULL AND precio_fijo > 0) OR
    (modalidad <> 'venta' AND precio_fijo IS NULL)),
  -- [RF-03.03] Una obra de porfolio se enseña, no se vende: no puede
  -- reservarse ni venderse.
  CONSTRAINT ck_obras_porfolio CHECK (
    modalidad <> 'porfolio' OR estado_obra IN ('borrador','publicada','retirada')),
  -- [RF-04.01] Un borrador no tiene fecha de publicación; el resto de estados, sí.
  CONSTRAINT ck_obras_publicacion CHECK ((estado_obra = 'borrador') = (publicada_en IS NULL)),
  CONSTRAINT fk_obras_artista FOREIGN KEY (id_artista)
    REFERENCES perfiles_artista (id_usuario) ON DELETE RESTRICT,
  -- [RF-03.02] [RNF-03] Índice para el catálogo: filtra por estado y modalidad.
  INDEX idx_obras_catalogo (estado_obra, modalidad)
) ENGINE = InnoDB;

-- [RF-04.01] [RF-04.05] Imágenes y vídeos de una obra.
-- [RNF-03] Los archivos NO están en MySQL: el navegador los sube directamente
-- a Cloudinary (con una firma que genera la API) y aquí se guardan solo sus
-- datos. La API comprueba formato, tamaño y duración con la respuesta de
-- Cloudinary antes de insertar la fila; estos CHECK son la última barrera.
-- Límites: 8 imágenes de 10 MB y 2 vídeos de 50 MB y 30 s por obra.
CREATE TABLE multimedia_obras (
  id_archivo         INT           AUTO_INCREMENT PRIMARY KEY,
  id_obra            INT           NOT NULL,
  tipo               ENUM('imagen','video') NOT NULL,
  -- Posición dentro de su tipo: imágenes 1 a 8 y vídeos 1 a 2.
  posicion           TINYINT       NOT NULL,
  cloudinary_public_id VARCHAR(255) COLLATE utf8mb4_bin NOT NULL,
  url_archivo        VARCHAR(500)  NOT NULL,
  formato            ENUM('jpg','png','webp','mp4','mov','webm') NOT NULL,
  tamano_bytes       INT           NOT NULL,
  duracion_segundos  DECIMAL(5,2)  NULL,
  texto_alternativo  VARCHAR(255)  NULL,
  creado_en          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  -- [RF-04.05] Como la posición no se repite dentro de su tipo y los vídeos
  -- solo pueden tener posición 1 o 2, una obra tiene como mucho 2 vídeos
  -- (y como mucho 8 imágenes).
  CONSTRAINT uq_multimedia_posicion UNIQUE (id_obra, tipo, posicion),
  -- Cada archivo de Cloudinary pertenece a una sola fila. Con el public_id
  -- la API borra el archivo de Cloudinary cuando se borra la fila.
  CONSTRAINT uq_multimedia_public_id UNIQUE (cloudinary_public_id),
  CONSTRAINT ck_multimedia_url CHECK (url_archivo LIKE 'https://%'),
  -- Reglas de las imágenes: posición 1-8, formato de imagen, 10 MB, sin duración.
  -- [RNF-02] y siempre con texto alternativo.
  -- Reglas de los vídeos: posición 1-2, formato de vídeo, 50 MB, 30 s.
  CONSTRAINT ck_multimedia_archivo CHECK (
    (tipo = 'imagen'
       AND posicion BETWEEN 1 AND 8
       AND formato IN ('jpg','png','webp')
       AND tamano_bytes BETWEEN 1 AND 10485760
       AND duracion_segundos IS NULL
       AND texto_alternativo IS NOT NULL AND CHAR_LENGTH(TRIM(texto_alternativo)) > 0)
    OR
    (tipo = 'video'
       AND posicion BETWEEN 1 AND 2
       AND formato IN ('mp4','mov','webm')
       AND tamano_bytes BETWEEN 1 AND 52428800
       AND duracion_segundos IS NOT NULL AND duracion_segundos > 0 AND duracion_segundos <= 30)),
  CONSTRAINT fk_multimedia_obra FOREIGN KEY (id_obra)
    REFERENCES obras (id_obra) ON DELETE CASCADE
) ENGINE = InnoDB;


-- -----------------------------------------------------------------------------
-- 3. VENTA A PRECIO FIJO, SUBASTAS Y PUJAS                     [RF-05] [RF-06]
-- -----------------------------------------------------------------------------

-- [RF-05.01] [RF-05.02] [RF-05.03] Una obra en venta recibe varias solicitudes
-- y el artista acepta una. "caducada": se aceptó, pero el comprador no pagó
-- en 24 horas.
CREATE TABLE solicitudes_compra (
  id_solicitud      INT       AUTO_INCREMENT PRIMARY KEY,
  id_obra           INT       NOT NULL,
  id_comprador      INT       NOT NULL,
  estado_solicitud  ENUM('pendiente','aceptada','rechazada','cancelada','caducada') NOT NULL DEFAULT 'pendiente',
  creada_en         DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  respondida_en     DATETIME  NULL,
  -- [RNF-04.01] Columna calculada: vale id_obra mientras la solicitud está
  -- aceptada y NULL en los demás casos. Al ser UNIQUE, una obra solo puede
  -- tener UNA solicitud aceptada: no hay dos ventas de la misma obra.
  id_obra_aceptada  INT GENERATED ALWAYS AS (
    CASE WHEN estado_solicitud = 'aceptada' THEN id_obra END) STORED,
  CONSTRAINT uq_solicitudes_aceptada UNIQUE (id_obra_aceptada),
  -- [RF-05.03] Pendiente = sin responder; cualquier otro estado = respondida.
  CONSTRAINT ck_solicitudes_respuesta CHECK ((estado_solicitud = 'pendiente') = (respondida_en IS NULL)),
  CONSTRAINT ck_solicitudes_fechas CHECK (respondida_en IS NULL OR respondida_en >= creada_en),
  CONSTRAINT fk_solicitudes_obra FOREIGN KEY (id_obra)
    REFERENCES obras (id_obra) ON DELETE RESTRICT,
  CONSTRAINT fk_solicitudes_comprador FOREIGN KEY (id_comprador)
    REFERENCES usuarios (id_usuario) ON DELETE RESTRICT
) ENGINE = InnoDB;

-- [RF-06.01] [RF-06.04] [RF-06.05]
-- "adjudicada": cerrada con pujas (gana la puja más alta).
-- "sin_pujas": cerrada sin ninguna puja.
CREATE TABLE subastas (
  id_subasta      INT            AUTO_INCREMENT PRIMARY KEY,
  id_obra         INT            NOT NULL,
  precio_salida   DECIMAL(10,2)  NOT NULL,
  inicio_en       DATETIME(3)    NOT NULL,
  cierre_en       DATETIME(3)    NOT NULL,
  estado_subasta  ENUM('programada','activa','adjudicada','sin_pujas','cancelada') NOT NULL DEFAULT 'programada',
  cerrada_en      DATETIME(3)    NULL,
  -- Igual que en solicitudes: una obra solo puede tener UNA subasta abierta
  -- (programada o activa) a la vez.
  id_obra_abierta INT GENERATED ALWAYS AS (
    CASE WHEN estado_subasta IN ('programada','activa') THEN id_obra END) STORED,
  CONSTRAINT uq_subastas_abierta UNIQUE (id_obra_abierta),
  -- [RF-06.01]
  CONSTRAINT ck_subastas_precio CHECK (precio_salida > 0),
  CONSTRAINT ck_subastas_fechas CHECK (cierre_en > inicio_en),
  -- [RF-06.05] Solo las subastas terminadas (adjudicada o sin pujas) tienen
  -- fecha de cierre real, y nunca anterior a la prevista.
  CONSTRAINT ck_subastas_cierre CHECK (
    (estado_subasta IN ('adjudicada','sin_pujas')) = (cerrada_en IS NOT NULL)),
  CONSTRAINT ck_subastas_cierre_real CHECK (cerrada_en IS NULL OR cerrada_en >= cierre_en),
  CONSTRAINT fk_subastas_obra FOREIGN KEY (id_obra)
    REFERENCES obras (id_obra) ON DELETE RESTRICT,
  -- [RF-06.04] Índice para el proceso que cierra las subastas vencidas.
  INDEX idx_subastas_cierre (estado_subasta, cierre_en)
) ENGINE = InnoDB;

-- [RF-06.02] [RF-06.03]
CREATE TABLE pujas (
  id_puja     INT            AUTO_INCREMENT PRIMARY KEY,
  id_subasta  INT            NOT NULL,
  id_pujador  INT            NOT NULL,
  importe     DECIMAL(10,2)  NOT NULL,
  -- Hora del servidor con milisegundos, puesta dentro de la transacción.
  creada_en   DATETIME(3)    NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  -- [RNF-04.02] Dos pujas de la misma subasta no pueden tener el mismo
  -- importe: siempre hay una única puja más alta, así que un único ganador.
  CONSTRAINT uq_pujas_importe UNIQUE (id_subasta, importe),
  CONSTRAINT ck_pujas_importe CHECK (importe > 0),
  CONSTRAINT fk_pujas_subasta FOREIGN KEY (id_subasta)
    REFERENCES subastas (id_subasta) ON DELETE RESTRICT,
  CONSTRAINT fk_pujas_pujador FOREIGN KEY (id_pujador)
    REFERENCES usuarios (id_usuario) ON DELETE RESTRICT
) ENGINE = InnoDB;


-- -----------------------------------------------------------------------------
-- 4. OPERACIONES Y PAGOS                               [RF-05.04] [RF-06.07] [RF-07]
-- -----------------------------------------------------------------------------

-- Una operación es la reserva de 24 horas para pagar una obra.
-- Nace de una solicitud aceptada O de una subasta adjudicada, nunca de las dos.
-- La obra, el comprador y el artista se obtienen con JOIN desde su origen.
CREATE TABLE operaciones (
  id_operacion      INT            AUTO_INCREMENT PRIMARY KEY,
  id_solicitud      INT            NULL,
  id_subasta        INT            NULL,
  -- Se guarda el importe porque el precio de la obra puede cambiar después:
  -- es el precio pactado en ese momento.
  importe_acordado  DECIMAL(10,2)  NOT NULL,
  estado_operacion  ENUM('pendiente_pago','pagada','vencida','cancelada') NOT NULL DEFAULT 'pendiente_pago',
  vence_pago_en     DATETIME       NOT NULL,
  creada_en         DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  -- [RNF-04.01] [RNF-04.02] Cada solicitud y cada subasta generan como mucho
  -- una operación.
  CONSTRAINT uq_operaciones_solicitud UNIQUE (id_solicitud),
  CONSTRAINT uq_operaciones_subasta UNIQUE (id_subasta),
  -- [RF-07.01] [RF-07.02] Exactamente un origen: o solicitud o subasta.
  CONSTRAINT ck_operaciones_origen CHECK (
    (id_solicitud IS NOT NULL AND id_subasta IS NULL) OR
    (id_solicitud IS NULL AND id_subasta IS NOT NULL)),
  CONSTRAINT ck_operaciones_importe CHECK (importe_acordado > 0),
  -- [RF-05.04] [RF-06.07] El plazo de pago es posterior a la reserva
  -- (la API lo fija en creada_en + 24 horas).
  CONSTRAINT ck_operaciones_plazo CHECK (vence_pago_en > creada_en),
  CONSTRAINT fk_operaciones_solicitud FOREIGN KEY (id_solicitud)
    REFERENCES solicitudes_compra (id_solicitud) ON DELETE RESTRICT,
  CONSTRAINT fk_operaciones_subasta FOREIGN KEY (id_subasta)
    REFERENCES subastas (id_subasta) ON DELETE RESTRICT,
  -- Índice para el proceso que marca como vencidas las reservas sin pagar.
  INDEX idx_operaciones_vencimiento (estado_operacion, vence_pago_en)
) ENGINE = InnoDB;

-- [RF-07.01] [RF-07.02] [RF-07.04] Pago con Stripe (modo de pruebas).
-- Relación 1:1 con operaciones: si un pago falla, se reintenta sobre la misma
-- fila y el mismo PaymentIntent.
-- [RNF-01] No hay datos de tarjeta: solo el identificador que devuelve Stripe.
CREATE TABLE pagos (
  id_pago                   INT           AUTO_INCREMENT PRIMARY KEY,
  id_operacion              INT           NOT NULL,
  -- Clave que se manda a Stripe para que, si la petición se repite, no cobre dos veces.
  clave_idempotencia        VARCHAR(100)  COLLATE utf8mb4_bin NOT NULL,
  stripe_payment_intent_id  VARCHAR(255)  COLLATE utf8mb4_bin NULL,
  estado_pago               ENUM('pendiente','confirmado','fallido','cancelado') NOT NULL DEFAULT 'pendiente',
  confirmado_en             DATETIME      NULL,
  creado_en                 DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  actualizado_en            DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  -- [RNF-04.03] Un solo pago por operación: un pago no se aplica dos veces.
  CONSTRAINT uq_pagos_operacion UNIQUE (id_operacion),
  CONSTRAINT uq_pagos_idempotencia UNIQUE (clave_idempotencia),
  CONSTRAINT uq_pagos_stripe UNIQUE (stripe_payment_intent_id),
  -- Solo un pago confirmado tiene fecha de confirmación.
  CONSTRAINT ck_pagos_confirmacion CHECK ((estado_pago = 'confirmado') = (confirmado_en IS NOT NULL)),
  CONSTRAINT fk_pagos_operacion FOREIGN KEY (id_operacion)
    REFERENCES operaciones (id_operacion) ON DELETE RESTRICT
) ENGINE = InnoDB;

-- [RF-07.03] Avisos (webhooks) que Stripe envía al servidor. Solo se considera
-- pagada una operación cuando llega aquí la confirmación firmada por Stripe.
-- [RNF-04.03] stripe_event_id es UNIQUE: si Stripe repite un aviso, no se
-- procesa dos veces.
CREATE TABLE eventos_stripe (
  id_evento          INT            AUTO_INCREMENT PRIMARY KEY,
  stripe_event_id    VARCHAR(255)   COLLATE utf8mb4_bin NOT NULL,
  tipo_evento        VARCHAR(100)   NOT NULL,
  id_pago            INT            NOT NULL,
  estado_reportado   ENUM('pendiente','confirmado','fallido','cancelado') NOT NULL,
  importe_reportado  DECIMAL(10,2)  NOT NULL,
  moneda_reportada   CHAR(3)        NOT NULL,
  resultado          ENUM('aplicado','ignorado','error') NULL,
  detalle            VARCHAR(255)   NULL,
  recibido_en        DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  procesado_en       DATETIME       NULL,
  CONSTRAINT uq_eventos_stripe UNIQUE (stripe_event_id),
  CONSTRAINT ck_eventos_importe CHECK (importe_reportado >= 0),
  -- Mientras no se procesa no tiene resultado; al procesarlo tiene las dos cosas.
  CONSTRAINT ck_eventos_proceso CHECK ((resultado IS NULL) = (procesado_en IS NULL)),
  CONSTRAINT fk_eventos_pago FOREIGN KEY (id_pago)
    REFERENCES pagos (id_pago) ON DELETE RESTRICT
) ENGINE = InnoDB;


-- -----------------------------------------------------------------------------
-- 5. MODERACIÓN                                     [RF-08.02] [RF-08.03] [RF-08.05]
-- -----------------------------------------------------------------------------

-- Registro de lo que hace un administrador. Cada acción afecta a una cuenta
-- o a una obra, según su tipo.
CREATE TABLE acciones_moderacion (
  id_accion            INT       AUTO_INCREMENT PRIMARY KEY,
  id_administrador     INT       NOT NULL,
  id_usuario_objetivo  INT       NULL,
  id_obra_objetivo     INT       NULL,
  tipo_accion          ENUM('suspender_cuenta','reactivar_cuenta','retirar_obra','restaurar_obra') NOT NULL,
  motivo               TEXT      NOT NULL,
  realizada_en         DATETIME  NOT NULL DEFAULT CURRENT_TIMESTAMP,
  -- Las acciones de cuenta llevan usuario y no obra; las de obra, al revés.
  CONSTRAINT ck_moderacion_objetivo CHECK (
    (tipo_accion IN ('suspender_cuenta','reactivar_cuenta')
       AND id_usuario_objetivo IS NOT NULL AND id_obra_objetivo IS NULL) OR
    (tipo_accion IN ('retirar_obra','restaurar_obra')
       AND id_obra_objetivo IS NOT NULL AND id_usuario_objetivo IS NULL)),
  -- Un administrador no puede suspenderse ni reactivarse a sí mismo.
  CONSTRAINT ck_moderacion_propia CHECK (
    id_usuario_objetivo IS NULL OR id_usuario_objetivo <> id_administrador),
  CONSTRAINT ck_moderacion_motivo CHECK (CHAR_LENGTH(TRIM(motivo)) > 0),
  CONSTRAINT fk_moderacion_admin FOREIGN KEY (id_administrador)
    REFERENCES usuarios (id_usuario) ON DELETE RESTRICT,
  CONSTRAINT fk_moderacion_usuario FOREIGN KEY (id_usuario_objetivo)
    REFERENCES usuarios (id_usuario) ON DELETE RESTRICT,
  CONSTRAINT fk_moderacion_obra FOREIGN KEY (id_obra_objetivo)
    REFERENCES obras (id_obra) ON DELETE RESTRICT
) ENGINE = InnoDB;


-- -----------------------------------------------------------------------------
-- Reglas que comprueba la API (necesitan consultar otras tablas)
-- Se hacen dentro de transacciones con bloqueo.
-- -----------------------------------------------------------------------------
--   [RF-08.02] Solo un usuario con es_administrador = TRUE modera.
--   [RF-05.01] [RF-06.03] Una cuenta suspendida no solicita compras ni puja,
--     y nadie solicita ni puja por una obra suya.
--   [RF-06.03] La primera puja es al menos el precio de salida; las siguientes
--     superan la más alta en 1 euro o más. Solo se puja con la subasta activa
--     y antes de cierre_en, según la hora del servidor.
--   [RF-06.04] [RF-06.05] Al llegar cierre_en, un proceso cierra la subasta:
--     adjudicada a la puja más alta o sin pujas.
--   [RF-05.04] [RF-06.07] Al aceptar una solicitud o adjudicar una subasta se
--     crea la operación con vence_pago_en = creada_en + 24 horas y la obra
--     pasa a "reservada".
--   [RF-04.01] Una obra publicada tiene al menos una imagen.
