<p align="center">
  <img src="diseno/logo.png" alt="Logotipo de pahartARTE" width="420">
</p>

# pahartARTE

Plataforma web para que estudiantes de arte y artistas emergentes de Jerez muestren su porfolio y vendan sus obras a precio fijo o en subasta. Proyecto intermodular de 2.º de Desarrollo de Aplicaciones Multiplataforma.

> **Estado: fase de análisis y diseño.** El repositorio contiene el diseño de la base de datos y de la interfaz. Todavía no hay código de la aplicación; el desarrollo está previsto entre enero y abril de 2027.

## Documentación

- [Anteproyecto](documentacion/anteproyecto.pdf) (16/10/2026)
- [Documento de diseño de la solución y arquitectura](documentacion/documento-de-diseno.pdf) (07/12/2026)

## Cómo se ve

<img src="diseno/capturas/inicio.png" alt="Inicio en escritorio" width="100%">

| Subasta en escritorio | Obra en móvil |
| --- | --- |
| <img src="diseno/capturas/subasta.png" alt="Obra en subasta en escritorio" width="560"> | <img src="diseno/capturas/obra-movil.png" alt="Ficha de obra en móvil" width="200"> |

- [Prototipo interactivo](https://www.figma.com/proto/M4V3pE97p837paWZCncjp9/pahartARTE?node-id=11-5681&starting-point-node-id=11%3A5681), con escritorio, móvil y administración
- [Archivo de Figma](https://www.figma.com/design/M4V3pE97p837paWZCncjp9/pahartARTE), con todas las pantallas
- Hoja de estilo en [imagen](diseno/hoja-de-estilo/hoja-de-estilo.png) y en [PDF](diseno/hoja-de-estilo/hoja-de-estilo.pdf)

## Qué permite hacer

| Perfil | Funciones |
| --- | --- |
| Visitante | Consultar obras, artistas y subastas; crear una cuenta |
| Usuario registrado | Solicitar la compra de obras, pujar y pagar |
| Artista | Publicar, editar y retirar obras, gestionar su perfil y responder solicitudes |
| Administrador | Suspender y reactivar cuentas y retirar obras |

## Base de datos

MySQL 8.4 con 13 tablas y 17 claves foráneas, definidas en [`bd/schema.sql`](bd/schema.sql).

![Modelo de datos](bd/modelo_de_datos.png)

## Tecnologías previstas

| Parte | Tecnología |
| --- | --- |
| Interfaz | Angular e Ionic (web adaptable y PWA) |
| API | Node.js y Express |
| Datos | MySQL y Sequelize |
| Acceso | bcrypt y JWT |
| Servicios | Stripe (modo de pruebas), Cloudinary y Mailtrap |
| Pruebas y entorno | Jest, Supertest y Docker Compose |

## Puesta en marcha

De momento se puede crear la base de datos.

### Requisitos

- Git
- MySQL 8.4, con MySQL Workbench o el cliente `mysql`

### Instalación

1. Clonar el repositorio y entrar en su carpeta:

   ```bash
   git clone https://github.com/andreszambranalinares-stack/pahartARTE.git
   cd pahartARTE
   ```

2. Crear la base de datos:

   ```bash
   mysql -u root -p -e "source bd/schema.sql"
   ```

   > `schema.sql` borra la base de datos `pahartarte` si existe y la vuelve a crear.

### Configuración

Copiar `.env.example` como `.env` y sustituir los valores de ejemplo (servidor, MySQL, sesiones, correo, Stripe y Cloudinary). Git ignora `.env`, así que las claves reales no se suben.

## Estructura

```text
pahartARTE/
├── documentacion/             Anteproyecto y documento de diseño
├── bd/
│   ├── schema.sql             Esquema de MySQL
│   └── modelo_de_datos.png    Diagrama entidad-relación
├── diseno/
│   ├── hoja-de-estilo/        Colores, tipografía y componentes
│   ├── capturas/              Muestra de la interfaz
│   └── logo.png
├── .env.example
├── .gitignore
└── README.md
```

## Autor

Andrés Zambrana Linares
