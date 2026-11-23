-- =====================================================================
-- Задание 3-1-2. Приемы моделирования взаимодействий процессов.
-- 05. Расширение модели хранения каркаса (задание 3-1-1) — PostgreSQL 16.
--
-- Взаимодействие процессов описывается через роли:
--   ROLE_PR       — ролевая структура шаблона: роль связывает процесс-владелец
--                   с процессами-участниками.
--                   MEMBER     — участник назначается событием «Назначение»
--                                (объект включается в состав владельца);
--                   SUBPROCESS — участник порождается оператором разветвления
--                                (FORK) по шаблону CHILD_TYPE_PR.
--   PROC_LINK     — экземпляры связей «процесс-владелец — роль — процесс-участник».
--   STATE_ACTION  — операторы, выполняемые при входе в состояние шаблона:
--                   FORK         — разветвление: породить подпроцесс роли (асинхронный старт);
--                   SIGNAL       — асинхронно послать решение всем участникам роли;
--                   SIGNAL_OWNER — асинхронно послать решение процессам-владельцам.
--   PROCESS_EVENT — очередь асинхронных событий (отправитель не ждет результата).
-- Синхронное взаимодействие — сторожевые условия с предикатами над состояниями
-- процессов-участников роли: в PREDICAT добавлены аргументы ID_ROLE, QUANT, OP
-- (общая модель предикатов с явными аргументами и оператором сравнения).
-- =====================================================================

-- Системные решения выполняются только событиями, пользователю недоступны
ALTER TABLE type_decision ADD COLUMN IF NOT EXISTS is_system SMALLINT NOT NULL DEFAULT 0
    CHECK (is_system IN (0, 1));
COMMENT ON COLUMN type_decision.is_system IS '1 — решение принимается только событием (асинхронным сигналом)';

-- Ролевая структура шаблонов
CREATE TABLE IF NOT EXISTS role_pr (
    id_role        SERIAL PRIMARY KEY,
    name           VARCHAR(100) NOT NULL UNIQUE,
    kind           VARCHAR(10)  NOT NULL CHECK (kind IN ('MEMBER', 'SUBPROCESS')),
    owner_type_pr  INTEGER NOT NULL REFERENCES type_process (id_type_pr) ON DELETE CASCADE, -- шаблон владельца
    id_class       INTEGER REFERENCES document_types (id),          -- MEMBER: класс участника (NULL — любой)
    child_type_pr  INTEGER REFERENCES type_process (id_type_pr),    -- SUBPROCESS: шаблон порождаемого процесса
    assign_state   INTEGER REFERENCES type_state (id_state),        -- MEMBER: состояние владельца, в котором разрешено назначение
    assign_dec     INTEGER REFERENCES type_decision (id_dec),       -- MEMBER: решение, посылаемое участнику при назначении
    min_cnt        INTEGER NOT NULL DEFAULT 1 CHECK (min_cnt >= 0),
    max_cnt        INTEGER NOT NULL DEFAULT 1 CHECK (max_cnt >= 1),
    CONSTRAINT role_pr_kind_args CHECK (
        (kind = 'SUBPROCESS' AND child_type_pr IS NOT NULL) OR (kind = 'MEMBER' AND child_type_pr IS NULL))
);
COMMENT ON TABLE role_pr IS 'Роли взаимодействия процессов (ролевая структура шаблона)';

-- Связи экземпляров процессов по ролям
CREATE TABLE IF NOT EXISTS proc_link (
    id_link        SERIAL PRIMARY KEY,
    id_owner       INTEGER NOT NULL REFERENCES process (id_process) ON DELETE CASCADE,
    id_role        INTEGER NOT NULL REFERENCES role_pr (id_role) ON DELETE CASCADE,
    id_member      INTEGER NOT NULL REFERENCES process (id_process) ON DELETE CASCADE,
    id_per         INTEGER REFERENCES users (id),            -- кто назначил / породил
    d_link         TIMESTAMPTZ NOT NULL DEFAULT now(),
    d_unlink       TIMESTAMPTZ,                              -- связь закрыта (участник исключен / подпроцесс отменен)
    CONSTRAINT proc_link_not_self CHECK (id_owner <> id_member)
);
CREATE UNIQUE INDEX IF NOT EXISTS proc_link_active_uq ON proc_link (id_owner, id_role, id_member) WHERE d_unlink IS NULL;
CREATE INDEX IF NOT EXISTS proc_link_member_idx ON proc_link (id_member);
COMMENT ON TABLE proc_link IS 'Экземпляры связей процессов по ролям (активные — D_UNLINK IS NULL)';

-- Операторы, выполняемые при входе в состояние
CREATE TABLE IF NOT EXISTS state_action (
    id_type_pr  INTEGER NOT NULL,
    id_state    INTEGER NOT NULL,
    num_act     INTEGER NOT NULL,                               -- порядок выполнения
    kind        VARCHAR(12) NOT NULL CHECK (kind IN ('FORK', 'SIGNAL', 'SIGNAL_OWNER')),
    id_role     INTEGER REFERENCES role_pr (id_role) ON DELETE CASCADE,  -- FORK, SIGNAL: роль участников
    id_dec      INTEGER REFERENCES type_decision (id_dec),               -- SIGNAL, SIGNAL_OWNER: посылаемое решение
    PRIMARY KEY (id_type_pr, id_state, num_act),
    FOREIGN KEY (id_type_pr, id_state) REFERENCES state (id_type_pr, id_state) ON DELETE CASCADE,
    CONSTRAINT state_action_args CHECK (
        (kind = 'FORK' AND id_role IS NOT NULL) OR
        (kind = 'SIGNAL' AND id_role IS NOT NULL AND id_dec IS NOT NULL) OR
        (kind = 'SIGNAL_OWNER' AND id_dec IS NOT NULL))
);
COMMENT ON TABLE state_action IS 'Операторы взаимодействия при входе в состояние (разветвление, сигналы)';

-- Очередь асинхронных событий
CREATE TABLE IF NOT EXISTS process_event (
    id_event     SERIAL PRIMARY KEY,
    kind         VARCHAR(12) NOT NULL CHECK (kind IN ('ASSIGN', 'SIGNAL', 'SIGNAL_OWNER')),
    id_process   INTEGER NOT NULL REFERENCES process (id_process) ON DELETE CASCADE, -- получатель
    id_dec       INTEGER NOT NULL REFERENCES type_decision (id_dec),               -- решение для получателя
    id_src       INTEGER REFERENCES process (id_process) ON DELETE SET NULL,       -- процесс-отправитель
    id_role      INTEGER REFERENCES role_pr (id_role) ON DELETE SET NULL,
    id_per       INTEGER REFERENCES users (id),                                    -- инициатор
    d_create     TIMESTAMPTZ NOT NULL DEFAULT now(),
    d_done       TIMESTAMPTZ,                                                      -- обработано
    o_res        INTEGER,                                                          -- результат make_decision у получателя
    o_msg        VARCHAR(255)
);
CREATE INDEX IF NOT EXISTS process_event_pending_idx ON process_event (id_event) WHERE d_done IS NULL;
COMMENT ON TABLE process_event IS 'Очередь асинхронных событий взаимодействия процессов';

-- Общая модель предиката с явными аргументами:
--   аргумент   — собственный процесс (ID_ROLE IS NULL) или участники роли ID_ROLE;
--   квантор    — QUANT: ALL (для всех участников, состав не пуст) / ANY (существует);
--   функции    — ТС (ID_STATE), ТР (ID_DEC), CHECK_ALL_PAR (YES_PAR);
--   оператор   — OP: '=' или '<>'.
ALTER TABLE predicat ADD COLUMN IF NOT EXISTS id_role INTEGER REFERENCES role_pr (id_role) ON DELETE CASCADE;
ALTER TABLE predicat ADD COLUMN IF NOT EXISTS quant VARCHAR(3) CHECK (quant IN ('ALL', 'ANY'));
ALTER TABLE predicat ADD COLUMN IF NOT EXISTS op VARCHAR(2) NOT NULL DEFAULT '=' CHECK (op IN ('=', '<>'));
ALTER TABLE predicat DROP CONSTRAINT IF EXISTS predicat_unique;
ALTER TABLE predicat DROP CONSTRAINT IF EXISTS predicat_not_empty;
ALTER TABLE predicat ADD CONSTRAINT predicat_not_empty
    CHECK (id_state IS NOT NULL OR id_dec IS NOT NULL OR yes_par IS NOT NULL OR id_role IS NOT NULL);
ALTER TABLE predicat ADD CONSTRAINT predicat_role_quant CHECK ((id_role IS NULL) = (quant IS NULL));
ALTER TABLE predicat ADD CONSTRAINT predicat_unique
    UNIQUE NULLS NOT DISTINCT (id_state, id_dec, yes_par, id_role, quant, op);
COMMENT ON COLUMN predicat.id_role IS 'Аргумент предиката: участники роли (NULL — собственный процесс)';
