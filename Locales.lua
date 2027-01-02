-- DreadSyndicate: 100% Bilingual Localization (ES / EN)
-- Guild rank names remain in English (fixed by WoW guild roster); all other strings translate cleanly.

local _, DS = ...

DS.LOCALES = {
    -- Core & Navigation
    MOTTO = {
        ES = "En las sombras, somos uno. Nos mueve el oro, el acero y la disciplina.",
        EN = "In the shadows, we are one. Driven by gold, steel, and discipline.",
    },
    SELECT_LANG_TITLE = {
        ES = "BIENVENIDO A DREAD SYNDICATE",
        EN = "WELCOME TO DREAD SYNDICATE",
    },
    SELECT_LANG_SUB = {
        ES = "Elige tu idioma para el Pacto de Sangre y toda la interfaz del Sindicato.",
        EN = "Choose your language for the Blood Oath and the entire Syndicate interface.",
    },
    CONTINUE = { ES = "Continuar", EN = "Continue" },
    CLOSE = { ES = "Cerrar", EN = "Close" },
    ACCEPT = { ES = "Aceptar", EN = "Accept" },
    CANCEL = { ES = "Cancelar", EN = "Cancel" },
    SEND = { ES = "Enviar", EN = "Send" },
    SEARCH = { ES = "Buscar...", EN = "Search..." },
    ALL = { ES = "Todos", EN = "All" },
    PREV = { ES = "< Ant", EN = "< Prev" },
    NEXT = { ES = "Sig >", EN = "Next >" },
    PAGE_OF = { ES = "Pág. %d / %d", EN = "Page %d / %d" },
    LOCKED_PROSPECT = { ES = "Bloqueado hasta completar las Pruebas de Slayer", EN = "Locked until Slayer Trials are completed" },

    -- Sidebar Tabs
    TAB_OVERVIEW = { ES = "Resumen & Pruebas",   EN = "Overview & Trials" },
    TAB_LEDGER   = { ES = "Libro de Sangre",     EN = "Blood Ledger" },
    TAB_BOUNTIES = { ES = "Contratos & Vendetta",EN = "Bounties & Vendetta" },
    TAB_BGS      = { ES = "Historial de BGs",    EN = "BG History" },
    TAB_OPS      = { ES = "Escuadras & Eventos", EN = "Squads & Events" },
    TAB_MAP      = { ES = "Radar",               EN = "Radar" },
    TAB_RANKINGS = { ES = "Rankings",            EN = "Rankings" },
    TAB_INFAMY   = { ES = "Salón de la Infamia", EN = "Hall of Infamy" },
    TAB_COMMAND  = { ES = "Mando & Disciplina",  EN = "Command & Discipline" },

    -- Public Portal Tabs
    TAB_HIRE     = { ES = "Contratar al Sindicato", EN = "Hire the Syndicate" },
    TAB_APPLY    = { ES = "Postular al Sindicato",  EN = "Apply to the Syndicate" },

    -- Sidebar Footer
    OATH_SEALED  = { ES = "Pacto de Sangre · Sellado", EN = "Blood Oath · Sealed" },
    DISCORD_BTN  = { ES = "Discord del Sindicato",     EN = "Syndicate Discord" },
    DISCORD_MODAL_TITLE = { ES = "DISCORD OFICIAL — <DREAD SYNDICATE>", EN = "OFFICIAL DISCORD — <DREAD SYNDICATE>" },
    DISCORD_MODAL_SUB   = {
        ES = "Invitación privada para miembros del Sindicato. Pulsa Ctrl + C para copiar el enlace y ábrelo en tu navegador o Discord.",
        EN = "Member invite for <Dread Syndicate>. Press Ctrl + C to copy the link and paste it in your browser or Discord.",
    },
    DISCORD_COPY_HINT = { ES = "Enlace seleccionado — pulsa Ctrl + C para copiar", EN = "Link highlighted — press Ctrl + C to copy" },
    REPORT_BTN   = { ES = "Reportar Error / Idea",     EN = "Report Bug / Idea" },
    SOS_BTN      = { ES = "SOS COMBATE",               EN = "COMBAT SOS" },

    -- Step 2: Rank Recognition
    RECOG_HEADER = { ES = "RECONOCIMIENTO DEL SINDICATO", EN = "SYNDICATE RECOGNITION" },
    RECOG_SUB    = { ES = "Identidad verificada en las filas de <Dread Syndicate>", EN = "Identity verified within the ranks of <Dread Syndicate>" },
    RECOG_PERKS  = { ES = "ESTATUS Y PRIVILEGIOS DE TU RANGO", EN = "YOUR RANK STATUS & PRIVILEGES" },
    RECOG_NEXT   = { ES = "Proceder al Pacto de Sangre >", EN = "Proceed to the Blood Oath >" },

    -- Step 3: Blood Oath
    OATH_TITLE = { ES = "EL PACTO DE SANGRE — CÓDIGO DEL SINDICATO", EN = "THE BLOOD OATH — SYNDICATE CODE" },
    OATH_INTRO = {
        ES = "Antes de desbloquear tus credenciales en Dread Syndicate, debes jurar el Código que nos mantiene invictos:",
        EN = "Before unlocking your Dread Syndicate credentials, you must swear the Code that keeps us unbroken:",
    },
    OATH_RULES = {
        ES = {
            "1. Uso obligatorio del addon DreadSyndicate actualizado mientras formes parte del Sindicato.",
            "2. Respeto absoluto a la cadena de mando y cumplimiento fiel de todo contrato aceptado.",
            "3. Cero trampas: prohibido pactar muertes (kill-trading) para inflar pruebas o puntos.",
            "4. Cero acoso fuera de contrato: respeta los Términos de Servicio en todo momento.",
            "5. Prohibido abusar del botón SOS o desertar de Battlegrounds en escuadra.",
        },
        EN = {
            "1. Mandatory use of an up-to-date DreadSyndicate addon while active in the Syndicate.",
            "2. Strict respect for the chain of command and full execution of every accepted contract.",
            "3. Zero cheating: kill-trading to boost trials, points, or titles is strictly forbidden.",
            "4. Zero obsessive griefing outside contracts: abide by Terms of Service at all times.",
            "5. Never abuse the SOS beacon or desert Syndicate Battleground squads.",
        },
    },
    OATH_WARN  = { ES = "Incumplir este Código conlleva expulsión inmediata.", EN = "Breaking this Code results in immediate expulsion." },
    OATH_CHECK = { ES = "He leído el Código y juro cumplirlo con sangre y acero.", EN = "I have read the Code and swear to uphold it in blood and steel." },
    OATH_SIGN  = { ES = "Firmar con Sangre", EN = "Sign in Blood" },
    OATH_SIGNED_ON = { ES = "Sellado el %s (v%s)", EN = "Sealed on %s (v%s)" },

    -- Trials (Prospect -> Slayer & Slayer -> Reaper)
    TRIAL_PROSPECT_TITLE = { ES = "PRUEBAS DE INICIACIÓN (Prospect -> Slayer)", EN = "INITIATION TRIALS (Prospect -> Slayer)" },
    TRIAL_REAPER_TITLE   = { ES = "PRUEBAS DE ÉLITE (Slayer -> Reaper)",       EN = "ELITE TRIALS (Slayer -> Reaper)" },
    TRIAL_BELOW_40 = {
        ES = "NIVEL %d / 40 — Pruebas en pausa. El contador y el plazo de 30 días comenzarán automáticamente al alcanzar Nivel 40.",
        EN = "LEVEL %d / 40 — Trials paused. Tracking and your 30-day deadline begin automatically at Level 40.",
    },
    TRIAL_BELOW_60 = {
        ES = "NIVEL %d / 60 — Debes alcanzar Nivel 60 para empezar a contabilizar las Pruebas de Reaper.",
        EN = "LEVEL %d / 60 — You must reach Level 60 before Reaper Trial progress begins counting.",
    },
    TRIAL_BRANCH_COMBAT = { ES = "Rama Combate (DPS / Tanque)", EN = "Combat Branch (DPS / Tank)" },
    TRIAL_BRANCH_HEALER = { ES = "Rama Sanador (Healer)",       EN = "Healer Branch" },
    PROSPECT_SEEK_ON  = { ES = "Pedir ayuda para BG",           EN = "Request BG Help" },
    PROSPECT_SEEK_OFF = { ES = "Buscando BG · Quitarme",        EN = "Seeking BG · Cancel" },
    DAYS_LEFT = { ES = "Plazo restante: %d días", EN = "Time left: %d days" },
    TENURE_DAYS = { ES = "Antigüedad Slayer: %d / %d días", EN = "Slayer Tenure: %d / %d days" },
    NO_DEADLINE = { ES = "Sin plazo máximo", EN = "No maximum deadline" },
    REQ_SOLO_KILLS = { ES = "Solo Kills Mundo Abierto (rival >= niv-2)", EN = "Open-World Solo Kills (rival >= lvl-2)" },
    REQ_GUILD_BGS  = { ES = "Battlegrounds con el Sindicato", EN = "Syndicate Battlegrounds" },
    REQ_BG_WINS    = { ES = "Victorias en BG con el Sindicato", EN = "Syndicate BG Wins" },
    REQ_TOTAL_BGS  = { ES = "Battlegrounds Totales", EN = "Total Battlegrounds" },
    REQ_TOP2_HEAL  = { ES = "Top 2 Sanación Sala (o #1 Equipo)", EN = "Top 2 Match Healing (or #1 Team)" },
    REQ_VOUCH      = { ES = "Aval (Vouch) de compañero", EN = "Syndicate Vouch" },
    REQ_REAPER_KILLS = { ES = "Bajas Mundo Abierto (Solo +1.0 / Dúo +0.5)", EN = "Open-World Kills (Solo +1.0 / Duo +0.5)" },
    REQ_REAPER_DUO = { ES = "Bajas en Dúo Mundo Abierto (máx. 2)", EN = "Open-World Duo Kills (max 2)" },
    REQ_SERVICE_CONTRACTS = { ES = "Contratos / Vendettas completados", EN = "Completed Bounties / Vendettas" },
    REQ_SERVICE_VOUCHES = { ES = "Avales entregados a Prospects", EN = "Vouches given to Prospects" },

    -- Blood Ledger & Kill Feed
    KILL_1 = { ES = "¡ASESINATO!",           EN = "KILL!" },
    KILL_2 = { ES = "¡ASESINATO DOBLE!",     EN = "DOUBLE KILL!" },
    KILL_3 = { ES = "¡ASESINATO TRIPLE!",    EN = "TRIPLE KILL!" },
    KILL_4 = { ES = "¡ASESINATO CUÁDRUPLE!", EN = "QUADRA KILL!" },
    KILL_5 = { ES = "¡PENTAKILL!",           EN = "PENTA KILL!" },
    ALLY_SLAIN = { ES = "HERMANO CAÍDO",     EN = "ALLY SLAIN" },
    VENDETTA_48H = { ES = "VENDETTA · 48H",  EN = "VENDETTA · 48H" },
    CLICK_MAP_HINT = { ES = "Clic -> Mapa (M)", EN = "Click -> Map (M)" },
    COMBAT_MAP_QUEUED = { ES = "Pin guardado: el mapa se abrirá al salir de combate.", EN = "Pin queued: World Map will open when combat ends." },
    TYPE_SOLO     = { ES = "SOLO",     EN = "SOLO" },
    TYPE_SQUAD    = { ES = "ESCUADRA", EN = "SQUAD" },
    TYPE_BOUNTY   = { ES = "CONTRATO", EN = "BOUNTY" },
    TYPE_VENDETTA = { ES = "VENDETTA", EN = "VENDETTA" },
    TYPE_LOSS     = { ES = "BAJA",     EN = "LOSS" },

    -- Bounties, Economy & Layering
    BOUNTY_ONLY   = { ES = "Contratos Oro",   EN = "Gold Contracts" },
    VENDETTA_ONLY = { ES = "Solo Vendettas",  EN = "Vendettas Only" },
    MIN_GOLD      = { ES = "Oro mín.:",       EN = "Min gold:" },
    HUNTER_CUT    = { ES = "Tu parte (%d%%): %dg · Tesorería: %dg", EN = "Your cut (%d%%): %dg · Treasury: %dg" },
    VIP_LOCKED    = { ES = "VIP (Reaper+)",   EN = "VIP (Reaper+)" },
    CLAIM_HUNT    = { ES = "Aceptar Caza (%d/2)", EN = "Claim Hunt (%d/2)" },
    HUNTERS_FULL  = { ES = "Cupo completo (2/2)", EN = "Full (2/2)" },
    PLAN_A_BTN    = { ES = "Plan A: Pedir Capa a Cliente", EN = "Plan A: Request Client Layer" },
    PLAN_B_BTN    = { ES = "Plan B: Capa Sindicato",       EN = "Plan B: Syndicate Layer" },
    MARK_VENDETTA = { ES = "+ Marcar Vendetta (%s)",       EN = "+ Mark Vendetta (%s)" },
    UNLIMITED     = { ES = "Ilimitadas",                   EN = "Unlimited" },
    CERT_TITLE    = { ES = "CERTIFICADO DE EJECUCIÓN — CONTRATO CUMPLIDO", EN = "EXECUTION CERTIFICATE — CONTRACT FULFILLED" },
    CERT_AUTO_SENT= { ES = "Notificación enviada automáticamente al cliente y a la Comandancia.", EN = "Notification automatically dispatched to client and Command." },
    CERT_PAY_INFO = {
        ES = "Liquidación (24h): en mano (Trade) al ejecutor o por correo in-game al Tesorero Oficial: %s",
        EN = "Settlement (24h): hand Trade to the slayer or in-game mail to Official Treasurer: %s",
    },

    -- Public Portal
    PUBLIC_OATH_QUOTE = {
        ES = "«Muchos buscan cobijo en una hermandad cualquiera; pocos sobreviven al Sindicato. Aquí el rango no se regala: se reclama con acero, sangre y pavor.»",
        EN = "\"Many seek shelter in an ordinary guild; few survive the Syndicate. Here, rank is never gifted — it is claimed in steel, blood, and dread.\"",
    },
    HIRE_TARGET   = { ES = "Nombre exacto del objetivo (Alianza):", EN = "Exact target name (Alliance):" },
    HIRE_ZONE     = { ES = "Zona aproximada:",                      EN = "Approximate zone:" },
    HIRE_GOLD     = { ES = "Oro ofrecido:",                         EN = "Gold reward:" },
    HIRE_SERVICE  = { ES = "Tipo de servicio:",                     EN = "Service type:" },
    HIRE_NOTES    = { ES = "Detalles (capa, clase, escolta...):",   EN = "Details (layer, class, escort...):" },
    HIRE_OFFICER  = { ES = "Oficial destinatario (opcional):",      EN = "Target Officer (optional):" },
    HIRE_OFFICER_AUTO = { ES = "Auto: Oficiales de Mando conectados", EN = "Auto: Online Command Officers" },
    HIRE_SUBMIT   = { ES = "Enviar Encargo Verificado",             EN = "Send Verified Contract" },
    HIRE_PAY_NOTE = {
        ES = "Sin viajes previos al buzón: pagas en 24h tras el Certificado de Ejecución (Trade o correo a %s). Impago = Lista Negra permanente.",
        EN = "No prior mailbox trip: pay within 24h after Execution Certificate (Trade or mail to %s). Non-payment = permanent Blacklist.",
    },
    APPLY_ROLE    = { ES = "Rama / Rol PvP:",                       EN = "PvP Branch / Role:" },
    APPLY_NOTE    = { ES = "Por qué quieres entrar y experiencia PvP:", EN = "Why you want to join & PvP experience:" },
    APPLY_SUBMIT  = { ES = "Enviar Postulación Verificada",         EN = "Send Verified Application" },
    PORTAL_SENDING = { ES = "Enviando a %s... esperando confirmación...", EN = "Sending to %s... awaiting confirmation..." },
    PORTAL_ACK_OK  = { ES = "¡Recibido por %s! Tu solicitud ya está en revisión.", EN = "Received by %s! Your submission is under review." },
    PORTAL_TIMEOUT = {
        ES = "Sin respuesta de %s (¿desconectado o Nombre Apellido distinto?). Prueba otro oficial conectado.",
        EN = "No reply from %s (offline or wrong First Last name?). Try another online officer.",
    },

    -- Squads & Events
    SUB_SQUADS    = { ES = "Buscador de Escuadras", EN = "Squad Finder" },
    SUB_EVENTS    = { ES = "Eventos & Torneos",     EN = "Events & Tournaments" },
    CREATE_SQUAD  = { ES = "+ Abrir Escuadra",      EN = "+ Open Squad" },
    CREATE_EVENT  = { ES = "+ Convocar Evento",     EN = "+ Schedule Event" },
    QUICK_QUEUE   = { ES = "Cola Rápida PvP",       EN = "Quick PvP Queue" },
    PRIZE_LABEL   = { ES = "Premio:",               EN = "Prize:" },
    NO_PRIZE      = { ES = "Solo Gloria",           EN = "Glory Only" },
    RSVP_YES      = { ES = "Voy",                   EN = "Going" },
    RSVP_MAYBE    = { ES = "Quizás",                EN = "Maybe" },
    RSVP_NO       = { ES = "No voy",                EN = "Decline" },

    -- Command & GM Vault
    CMD_INBOX     = { ES = "Clientes & Postulaciones", EN = "Clients & Apps" },
    CMD_AUDIT     = { ES = "Auditoría & Disciplina",   EN = "Audit & Discipline" },
    CMD_BROADCAST = { ES = "Difusiones",               EN = "Broadcasts" },
    CMD_GM_VAULT  = { ES = "Buzón GM",                 EN = "GM Vault" },
    GM_ACTIVE     = { ES = "Bandeja Activa",           EN = "Active Inbox" },
    GM_ARCHIVED   = { ES = "Archivados",               EN = "Archived" },

    -- Graduation & Ceremonies
    SLAYER_CEREMONY_HEAD = { ES = "PRUEBAS SUPERADAS", EN = "TRIALS COMPLETED" },
    SLAYER_CEREMONY_BODY = {
        ES = "Ya no eres un aspirante. Te has ganado tu sitio entre nosotros.",
        EN = "You are no longer a prospect. You have claimed your place among us.",
    },
    SLAYER_NEW_RANK = { ES = "NUEVO RANGO: SLAYER", EN = "NEW RANK: SLAYER" },
    REAPER_CEREMONY_HEAD = { ES = "ASCENSO DE ÉLITE — LA HOJA DEL SEGADOR", EN = "ELITE ASCENSION — BLADE OF THE REAPER" },
    REAPER_CEREMONY_BODY = {
        ES = "Cien sombras caídas avalan tu nombre. Desde hoy cazas por encima del resto: 60% de botín, contratos VIP, 3 Vendettas semanales y sigilo ante los Slayers.",
        EN = "A hundred fallen foes bear witness to your name. From today you hunt above the rest: 60% bounty cut, VIP contracts, 3 weekly Vendettas, and stealth from Slayers.",
    },
    REAPER_NEW_RANK = { ES = "NUEVO RANGO: REAPER", EN = "NEW RANK: REAPER" },
    CONGRATS_BTN = { ES = "Felicitar en /g", EN = "Congratulate in /g" },

    -- Hall of Infamy Alerts
    THRONE_SEIZED = { ES = "¡TRONO ARREBATADO — NUEVO #1!", EN = "THRONE SEIZED — NEW #1!" },
    NEW_EVENT_ALERT = { ES = "NUEVO EVENTO DEL SINDICATO", EN = "NEW SYNDICATE EVENT" },
}

-- 8 Personalized Rank Recognition Cards (shown at Step 2 BEFORE Blood Oath)
DS.RANK_RECOGNITION = {
    [0] = {
        epithet = { ES = "Soberano de las Sombras", EN = "Sovereign of Shadows" },
        greeting = {
            ES = "Bienvenido de vuelta, %s. El Sindicato responde a una sola voluntad: la tuya. Tienes autoridad absoluta sobre el Código, los contratos, la tesorería y el Buzón Privado de Mando.",
            EN = "Welcome back, %s. The Syndicate answers to one will alone: yours. You hold absolute command over the Code, contracts, treasury, and the Private GM Vault.",
        },
        perks = {
            ES = "Reparto 70% · Vendettas Ilimitadas · Visibilidad total en Mapa (0–7) · Difusiones y Eventos · Buzón GM exclusivo",
            EN = "70% Cut · Unlimited Vendettas · Full Map Oversight (0–7) · Broadcasts & Events · Exclusive GM Vault",
        },
    },
    [1] = {
        epithet = { ES = "Voz del Consejo Supremo", EN = "Voice of the High Council" },
        greeting = {
            ES = "Saludos, %s. Como Dread Consul sostienes las fasces del Sindicato: diriges operaciones, validas clientes y ejecutas nuestra ley.",
            EN = "Greetings, %s. As Dread Consul you bear the Syndicate's authority: directing operations, vetting clients, and enforcing discipline across the ranks.",
        },
        perks = {
            ES = "Reparto 70% · Vendettas Ilimitadas · Visibilidad en Mapa (1–7) · Panel de Mando, Difusiones y Eventos",
            EN = "70% Cut · Unlimited Vendettas · Map Oversight (1–7) · Command Panel, Broadcasts & Events",
        },
    },
    [2] = {
        epithet = { ES = "Estratega de Sangre y Guerra", EN = "Strategist of Blood and War" },
        greeting = {
            ES = "Firmes, %s. Como Dread Commander lideras nuestras escuadras en Battlegrounds y cacerías masivas. Tu voz marca el ritmo del asalto.",
            EN = "Stand ready, %s. As Dread Commander you lead our Battleground squads and warbands. Your call dictates the tempo of the slaughter.",
        },
        perks = {
            ES = "Reparto 70% · Vendettas Ilimitadas · Visibilidad en Mapa (2–7) · Panel de Mando, Difusiones y Eventos",
            EN = "70% Cut · Unlimited Vendettas · Map Oversight (2–7) · Command Panel, Broadcasts & Events",
        },
    },
    [3] = {
        epithet = { ES = "Guardián del Sello", EN = "Keeper of the Seal" },
        greeting = {
            ES = "Honor y acero, %s. Como Warden perteneces a la guardia veterana que protege el Código y lidera con el ejemplo en cada frente.",
            EN = "Steel and honor, %s. As Warden you stand among the veteran guard safeguarding the Code and leading by example on every front.",
        },
        perks = {
            ES = "Reparto 70% · Contratos VIP · 5 Vendettas/semana · Visibilidad en Mapa (3–7)",
            EN = "70% Cut · VIP Contracts · 5 Vendettas/week · Map Oversight (3–7)",
        },
    },
    [4] = {
        epithet = { ES = "Hoja de Élite del Sindicato", EN = "Elite Blade of the Syndicate" },
        greeting = {
            ES = "Temido entre enemigos, %s. Como Reaper has superado la prueba de fuego al 60 y cazas fuera del radar de los rangos inferiores.",
            EN = "Feared by rivals, %s. As Reaper you conquered the level 60 elite trials and stalk unseen by lower ranks.",
        },
        perks = {
            ES = "Reparto 60% · Contratos VIP (>=25g) · 3 Vendettas/semana · Sigilo ante Slayers · Distintivo [REAPER]",
            EN = "60% Cut · VIP Contracts (>=25g) · 3 Vendettas/week · Hidden from Slayers · [REAPER] Insignia",
        },
    },
    [5] = {
        epithet = { ES = "Ejecutor Juramentado", EN = "Sworn Executioner" },
        greeting = {
            ES = "Bienvenido a las sombras, %s. Como Slayer tienes acceso completo al Sindicato. Cumple contratos, reclama gloria en el Salón de la Infamia y forja tu camino hacia Reaper.",
            EN = "Welcome to the shadows, %s. As Slayer you hold full Syndicate access. Claim bounties, fight for the Hall of Infamy, and forge your path to Reaper.",
        },
        perks = {
            ES = "Acceso 100% · Reparto 40% · 1 Vendetta/semana · Mapa sobre Slayers/Prospects · Acceso a Pruebas de Reaper al 60",
            EN = "100% Access · 40% Cut · 1 Vendetta/week · Map visibility over Slayers/Prospects · Reaper Trials at 60",
        },
    },
    [6] = {
        epithet = { ES = "Hoja en Reserva", EN = "Reserve Blade" },
        greeting = {
            ES = "Saludos, %s. Como Associate mantienes tu vínculo operativo con el Sindicato y acceso a nuestras herramientas de caza y escuadras.",
            EN = "Greetings, %s. As Associate you keep your operational link to the Syndicate and access to our hunting and squad tools.",
        },
        perks = {
            ES = "Acceso operativo · Reparto 40% · 1 Vendetta/semana · Buscador de Escuadras y Eventos",
            EN = "Operational Access · 40% Cut · 1 Vendetta/week · Squad Finder & Events",
        },
    },
    [7] = {
        epithet = { ES = "Aspirante bajo Prueba", EN = "Initiate Under Trial" },
        greeting = {
            ES = "Has entrado en territorio de cazadores, %s. Como Prospect aún debes demostrar tu valía: supera tus Pruebas (a partir de Nivel 40) en 30 días para ganar el rango Slayer y desbloquear el 100% del addon.",
            EN = "You have stepped onto hunting grounds, %s. As Prospect you must prove your worth: complete your Trials (starting at Level 40) within 30 days to claim Slayer and unlock 100% of the addon.",
        },
        perks = {
            ES = "Panel de Pruebas activo · Botón de ayuda BG · Al ascender a Slayer desbloquearás Contratos, Mapa, Escuadras e Infamia",
            EN = "Active Trials Panel · BG Help toggle · Reaching Slayer unlocks Bounties, Map, Squads & Hall of Infamy",
        },
    },
}

-- 9 Hall of Infamy Honorific Titles (100% bilingual ES / EN + bespoke prestige crests)
DS.INFAMY_TITLES = {
    { id = "CHAMPION",    cat = "GLOBAL", es = "El Campeón del Pavor",  en = "The Champion of Dread", metric = "pts",          minVal = 1,  icon = "Interface\\Icons\\INV_Crown_01",            hex = "FFFFD740", color = { 1.00, 0.84, 0.25 }, descES = "#1 Global en Crédito del Sindicato", descEN = "#1 Overall Syndicate Credit" },
    { id = "CRIMSON",     cat = "WORLD",  es = "La Hoja Carmesí",       en = "The Crimson Blade",     metric = "soloKills",    minVal = 1,  icon = "Interface\\Icons\\INV_Sword_04",            hex = "FFE03540", color = { 0.88, 0.21, 0.25 }, descES = "Top Solo Kills en Mundo Abierto",    descEN = "Top Open-World Solo Kills" },
    { id = "EXECUTIONER", cat = "WORLD",  es = "El Verdugo",            en = "The Executioner",       metric = "bounties",     minVal = 1,  icon = "Interface\\Icons\\INV_Axe_09",              hex = "FFE5A93C", color = { 0.90, 0.66, 0.24 }, descES = "Top Contratos ejecutados",           descEN = "Top Completed Bounties" },
    { id = "GILDED",      cat = "WORLD",  es = "La Mano Dorada",        en = "The Gilded Hand",       metric = "goldRaised",   minVal = 1,  icon = "Interface\\Icons\\INV_Misc_Coin_02",        hex = "FFF5CC5C", color = { 0.96, 0.80, 0.36 }, descES = "Top Oro recaudado al Sindicato",     descEN = "Top Gold Raised for Syndicate" },
    { id = "NEMESIS",     cat = "WORLD",  es = "El Némesis",            en = "The Nemesis",           metric = "vendettas",    minVal = 1,  icon = "Interface\\Icons\\Spell_Shadow_DeathScream", hex = "FFD93848", color = { 0.85, 0.22, 0.28 }, descES = "Top Venganzas (Vendettas)",          descEN = "Top Vendettas Executed" },
    { id = "PHANTOM",     cat = "WORLD",  es = "El Fantasma",           en = "The Phantom",           metric = "currentStreak",minVal = 10, icon = "Interface\\Icons\\Ability_Stealth",         hex = "FFB898E8", color = { 0.72, 0.60, 0.91 }, descES = "Mayor racha viva sin morir (mín. 10 + Sangre Fresca)", descEN = "Longest living streak (min 10 + Fresh Blood)" },
    { id = "WARBRINGER",  cat = "BG",     es = "El Azote de la Guerra", en = "The Warbringer",        metric = "bgWins",       minVal = 1,  icon = "Interface\\Icons\\INV_BannerPVP_01",        hex = "FFE85A34", color = { 0.91, 0.35, 0.20 }, descES = "Top Battlegrounds ganadas",          descEN = "Top Battleground Wins" },
    { id = "BLOODWEAVER", cat = "BG",     es = "El Tejesangre",         en = "The Bloodweaver",       metric = "bgTopHeal",    minVal = 1,  icon = "Interface\\Icons\\Spell_Holy_FlashHeal",    hex = "FF6EE098", color = { 0.43, 0.88, 0.60 }, descES = "Top Healer en BGs (#1 equipo / Top 2 sala)", descEN = "Top BG Healer (#1 team / Top 2 match)" },
    { id = "SOULFORGER",  cat = "BG",     es = "El Forjador de Almas",  en = "The Soulforger",        metric = "vouchesGiven", minVal = 1,  icon = "Interface\\Icons\\INV_Shield_06",           hex = "FF78B4E8", color = { 0.47, 0.71, 0.91 }, descES = "Top Mentor de Prospects (avales)",   descEN = "Top Prospect Mentor (vouches)" },
}

-- Tab First-Visit Guides (shown once when a newly promoted Slayer opens each unlocked tab)
DS.TAB_GUIDES = {
    LEDGER = {
        ES = "Aquí queda registrado cada combate real en Mundo Abierto (nunca BGs ni duelos). Filtra por tipo, zona o nombre; los totales se guardan para siempre.",
        EN = "Every verified Open-World PvP kill and death is logged here (never BGs or duels). Filter by type, zone, or name; lifetime totals are kept forever.",
    },
    BOUNTIES = {
        ES = "Tablón oficial de Contratos en oro y Vendettas 48h. Máximo 2 cazadores por contrato, salto de capa Plan A/B y reparto automático según tu rango (40%/60%/70%).",
        EN = "Official board of gold Bounties and 48h Vendettas. Max 2 hunters per contract, Plan A/B layer hopping, and automatic rank-based cuts (40%/60%/70%).",
    },
    BGS = {
        ES = "Archivo estilo LoL exclusivo de Battlegrounds. Registra victorias, daño, sanación, medallas y te permite dar Aval (Vouch) a Prospects de tu escuadra.",
        EN = "LoL-style Battleground archive. Tracks wins, damage, healing, medals, and lets you Vouch for Prospects in your squad.",
    },
    OPS = {
        ES = "Organiza escuadras PvP al instante sin saturar el chat y apúntate a Torneos Internos y Cacerías oficiales convocadas por la Comandancia.",
        EN = "Form PvP squads without spamming guild chat and RSVP to official Tournaments and Mass Hunts hosted by Command.",
    },
    MAP = {
        ES = "Radar táctico en tiempo real. La visibilidad fluye estrictamente de arriba hacia abajo: solo ves a tu rango e inferiores, también sobre el Mapa (M).",
        EN = "Live tactical radar. Visibility flows strictly top-down: you only see your rank and below, also rendered directly on the World Map (M).",
    },
    RANKINGS = {
        ES = "Clasificación de Crédito del Sindicato, rachas y actividad PvP de todos los hermanos.",
        EN = "Syndicate Credit leaderboard, streaks, and PvP activity across all members.",
    },
    INFAMY = {
        ES = "Los 9 Tronos Honoríficos del Sindicato. Quien supera al campeón arrebata el título al instante y suma días y horas de reinado en la crónica eterna.",
        EN = "The 9 Honorific Thrones of the Syndicate. Surpassing the holder seizes the title immediately and accumulates reign days and hours in the chronicle.",
    },
    COMMAND = {
        ES = "Centro de Mando para oficiales: gestión de clientes y morosos, auditoría de addon, difusiones visuales y Buzón GM privado.",
        EN = "Officer Command hub: client and defaulter management, addon audit, visual broadcasts, and the private GM Vault.",
    },
}

-- Random /g Congratulation Pools (natural, never robotic)
DS.CONGRATS_SLAYER = {
    ES = {
        "¡Bienvenido a las sombras, %s! Ya eres uno de los nuestros. ¡Por el Sindicato!",
        "¡Enhorabuena %s! Pruebas superadas con acero. ¡A disfrutar del rango Slayer!",
        "¡Grande %s! Te has ganado el sello de sangre. ¡Bienvenido, Slayer!",
        "¡Brutal %s! Ya dejaste atrás el rango Prospect, ahora empieza la verdadera caza.",
        "¡A la altura del Sindicato, %s! Felicidades por el ascenso a Slayer.",
    },
    EN = {
        "Welcome to the shadows, %s! You are one of us now. For the Syndicate!",
        "Grats %s! Trials conquered in steel. Wear the Slayer rank with pride!",
        "Well earned, %s! The blood seal is yours. Welcome, Slayer!",
        "Huge grats %s! Prospect days are behind you — now the real hunt begins.",
        "Worthy of the Syndicate, %s! Congrats on claiming Slayer!",
    },
}

DS.CONGRATS_REAPER = {
    ES = {
        "¡RESPETO TOTAL, %s! Nuevo REAPER en el Sindicato. ¡Que tiemble la Alianza!",
        "¡Impresionante, %s! Has conquistado las Pruebas de Élite. ¡Larga vida al nuevo Reaper!",
        "¡Brutal hazaña, %s! Ya cazas entre la élite del Sindicato. ¡Enhorabuena, Reaper!",
        "¡Se suma otra hoja de élite! Felicidades %s por alcanzar el rango Reaper.",
    },
    EN = {
        "PURE RESPECT, %s! A new REAPER rises in the Syndicate. Let the Alliance tremble!",
        "Unreal work, %s! Elite Trials crushed. Long live our newest Reaper!",
        "Massive achievement, %s! You hunt among the Syndicate elite now. Grats, Reaper!",
        "Another elite blade joins the shadows! Huge congrats %s on Reaper!",
    },
}

function DS.L(key, ...)
    local entry = DS.LOCALES[key]
    if not entry then return key end
    local lang = DS.GetLang()
    local str = entry[lang] or entry.EN or key
    if select("#", ...) > 0 and type(str) == "string" then
        local ok, formatted = pcall(string.format, str, ...)
        if ok then return formatted end
    end
    return str
end

function DS.T(es, en)
    return DS.GetLang() == "ES" and es or en
end

function DS.GetRandomCongrats(targetName, rank)
    local lang = DS.GetLang()
    local pool = (rank == "Reaper") and DS.CONGRATS_REAPER[lang] or DS.CONGRATS_SLAYER[lang]
    pool = pool or DS.CONGRATS_SLAYER.EN
    local pick = pool[math.random(1, #pool)]
    return string.format(pick, DS.SafeStr(targetName, ""))
end
