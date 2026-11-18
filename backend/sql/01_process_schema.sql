-- =====================================================================
-- Задание 3-1-1. Каркас описания и исполнения процессов.
-- 01. Модель хранения (метаданные) — PostgreSQL 16.
--
-- Конструктор процессов (паттерн «Приспособленец»: шаблон описывается
-- один раз и используется многими экземплярами):
--   TYPE_STATE     — справочник типовых состояний
--   TYPE_DECISION  — справочник типовых решений
--   GR_PERSON      — группы пользователей (сопоставлены ролям системы)
--   TYPE_PROCESS   — классификатор процессов и шаблоны процессов
--   STATE          — состав состояний шаблона (FLAG_BEG / FLAG_END)
--   DECISION       — допустимые решения в состоянии шаблона
--   ACCESS_STATE   — права доступа групп к состоянию шаблона
--   PREDICAT       — предикаты (состояния, решения, параметров)
--   FORMULA        — сторожевые условия переходов в форме ДНФ
--   CLASS_PARAM    — ограничения на значения параметров класса объектов
-- Исполнитель процессов:
--   PROCESS        — экземпляры процессов для объектов (кадровых заявок)
--   TRAJECTORY     — траектория движения экземпляра процесса
--
-- Классом объектов является тип кадрового документа (document_types),
-- объектом (изделием в терминах методички) — кадровая заявка
-- (document_requests), сотрудником, принимающим решение, — пользователь (users).
-- =====================================================================

-- Справочник типовых состояний
CREATE TABLE IF NOT EXISTS type_state (
    id_state  SERIAL PRIMARY KEY,
    name      VARCHAR(100) NOT NULL UNIQUE,   -- наименование состояния
    sh_name   VARCHAR(10)                     -- краткое имя (код) состояния
);
COMMENT ON TABLE type_state IS 'Справочник типовых состояний процессов';

-- Справочник типовых решений
CREATE TABLE IF NOT EXISTS type_decision (
    id_dec    SERIAL PRIMARY KEY,
    name      VARCHAR(100) NOT NULL UNIQUE,   -- наименование решения
    sh_name   VARCHAR(10),                    -- краткое имя решения
    code      VARCHAR(30) NOT NULL UNIQUE     -- программный код решения (используется API)
);
COMMENT ON TABLE type_decision IS 'Справочник типовых решений';

-- Группы пользователей. Пользователь входит в группу через свою роль.
CREATE TABLE IF NOT EXISTS gr_person (
    id_gr     SERIAL PRIMARY KEY,
    name      VARCHAR(100) NOT NULL UNIQUE,
    role_name VARCHAR(64) UNIQUE              -- код роли (roles.name)
);
COMMENT ON TABLE gr_person IS 'Группы пользователей, получающие доступ к состояниям процессов';

-- Классификатор процессов и шаблоны (типовые процессы).
-- Узел с IS_TEMPLATE = 0 — раздел классификатора, IS_TEMPLATE = 1 — шаблон.
CREATE TABLE IF NOT EXISTS type_process (
    id_type_pr    SERIAL PRIMARY KEY,
    name          VARCHAR(150) NOT NULL UNIQUE,
    parent_id     INTEGER REFERENCES type_process (id_type_pr),           -- родитель в классификаторе
    id_class      INTEGER REFERENCES document_types (id) ON DELETE SET NULL, -- класс объектов (NULL — для всех классов)
    base_process  INTEGER REFERENCES type_process (id_type_pr),           -- процесс-база (для процесса изменения)
    proto_process INTEGER REFERENCES type_process (id_type_pr),           -- прототип, из которого скопирован шаблон
    n             INTEGER NOT NULL DEFAULT 1 CHECK (n > 0),               -- макс. число экземпляров на один объект
    is_template   SMALLINT NOT NULL DEFAULT 1 CHECK (is_template IN (0, 1)),
    descr         TEXT
);
COMMENT ON TABLE type_process IS 'Классификатор процессов и шаблоны процессов';
COMMENT ON COLUMN type_process.n IS 'Ограничение на количество экземпляров процесса для одного объекта';

-- Состав состояний шаблона
CREATE TABLE IF NOT EXISTS state (
    id_type_pr INTEGER  NOT NULL REFERENCES type_process (id_type_pr) ON DELETE CASCADE,
    id_state   INTEGER  NOT NULL REFERENCES type_state (id_state),
    flag_beg   SMALLINT NOT NULL DEFAULT 0 CHECK (flag_beg IN (0, 1)),  -- начальное состояние
    flag_end   SMALLINT NOT NULL DEFAULT 0 CHECK (flag_end IN (0, 1)),  -- конечное состояние
    PRIMARY KEY (id_type_pr, id_state)
);
COMMENT ON TABLE state IS 'Допустимые состояния шаблона процесса';

-- Допустимые решения в состоянии шаблона
CREATE TABLE IF NOT EXISTS decision (
    id_type_pr INTEGER NOT NULL,
    id_state   INTEGER NOT NULL,
    id_dec     INTEGER NOT NULL REFERENCES type_decision (id_dec),
    PRIMARY KEY (id_type_pr, id_state, id_dec),
    FOREIGN KEY (id_type_pr, id_state) REFERENCES state (id_type_pr, id_state) ON DELETE CASCADE
);
COMMENT ON TABLE decision IS 'Допустимые решения в состоянии шаблона процесса';

-- Права доступа групп к состоянию
CREATE TABLE IF NOT EXISTS access_state (
    id_type_pr INTEGER NOT NULL,
    id_state   INTEGER NOT NULL,
    id_gr      INTEGER NOT NULL REFERENCES gr_person (id_gr),
    PRIMARY KEY (id_type_pr, id_state, id_gr),
    FOREIGN KEY (id_type_pr, id_state) REFERENCES state (id_type_pr, id_state) ON DELETE CASCADE
);
COMMENT ON TABLE access_state IS 'Группы, которые могут принимать решения в состоянии';

-- Предикаты. Хранится тройка условий равенства; NULL — условие не проверяется.
--   ID_STATE  — предикат состояния:  Состояние_в_позиции = ID_STATE
--   ID_DEC    — предикат решения:    Решение_в_позиции   = ID_DEC
--   YES_PAR   — предикат параметра:  CHECK_ALL_PAR(объект) = YES_PAR
CREATE TABLE IF NOT EXISTS predicat (
    id_pred  SERIAL PRIMARY KEY,
    id_state INTEGER REFERENCES type_state (id_state),
    id_dec   INTEGER REFERENCES type_decision (id_dec),
    yes_par  SMALLINT CHECK (yes_par IN (0, 1)),
    CONSTRAINT predicat_not_empty CHECK (id_state IS NOT NULL OR id_dec IS NOT NULL OR yes_par IS NOT NULL),
    CONSTRAINT predicat_unique UNIQUE NULLS NOT DISTINCT (id_state, id_dec, yes_par)
);
COMMENT ON TABLE predicat IS 'Предикаты сторожевых условий';

-- Сторожевое условие перехода в состояние ID_NEXT_STATE в форме ДНФ:
--   OR по NUM_DIS ( AND по NUM_CON ( PREDICAT ) )
CREATE TABLE IF NOT EXISTS formula (
    id_type_pr    INTEGER NOT NULL,
    id_next_state INTEGER NOT NULL,
    num_dis       INTEGER NOT NULL,  -- номер дизъюнкта (конъюнкции)
    num_con       INTEGER NOT NULL,  -- номер предиката внутри конъюнкции
    id_pred       INTEGER NOT NULL REFERENCES predicat (id_pred),
    PRIMARY KEY (id_type_pr, id_next_state, num_dis, num_con),
    FOREIGN KEY (id_type_pr, id_next_state) REFERENCES state (id_type_pr, id_state) ON DELETE CASCADE
);
COMMENT ON TABLE formula IS 'Сторожевые условия переходов (ДНФ из предикатов)';

-- Ограничения на значения параметров класса объектов (тип документа)
CREATE TABLE IF NOT EXISTS class_param (
    id_par   SERIAL PRIMARY KEY,
    id_class INTEGER NOT NULL REFERENCES document_types (id) ON DELETE CASCADE,
    par_name VARCHAR(120) NOT NULL,                                     -- имя поля заявки
    par_kind VARCHAR(10)  NOT NULL CHECK (par_kind IN ('text', 'date', 'number', 'file')),
    required SMALLINT NOT NULL DEFAULT 1 CHECK (required IN (0, 1)),
    min_val  NUMERIC,                                                   -- для number
    max_val  NUMERIC,
    UNIQUE (id_class, par_name)
);
COMMENT ON TABLE class_param IS 'Ограничения на значения параметров объектов класса';

-- Экземпляры процессов
CREATE TABLE IF NOT EXISTS process (
    id_process SERIAL PRIMARY KEY,
    id_type_pr INTEGER NOT NULL REFERENCES type_process (id_type_pr),
    id_prod    INTEGER NOT NULL REFERENCES document_requests (id) ON DELETE CASCADE, -- объект процесса
    id_per     INTEGER REFERENCES users (id),                                       -- инициатор
    d_beg      TIMESTAMPTZ NOT NULL DEFAULT now(),
    d_end      TIMESTAMPTZ                                                          -- дата завершения
);
CREATE INDEX IF NOT EXISTS process_id_prod_idx ON process (id_prod);
COMMENT ON TABLE process IS 'Экземпляры процессов, созданные по шаблонам';

-- Траектория движения процесса. Последняя позиция (ID_DEC IS NULL) — текущая.
CREATE TABLE IF NOT EXISTS trajectory (
    id_process INTEGER NOT NULL REFERENCES process (id_process) ON DELETE CASCADE,
    num_pos    INTEGER NOT NULL,                                -- локальный номер позиции
    id_state   INTEGER NOT NULL REFERENCES type_state (id_state),
    id_dec     INTEGER REFERENCES type_decision (id_dec),       -- принятое в позиции решение
    id_per     INTEGER REFERENCES users (id),                   -- кто принял решение
    d_beg      TIMESTAMPTZ NOT NULL DEFAULT now(),              -- вход в состояние
    d_time     TIMESTAMPTZ,                                     -- время принятия решения
    comment    TEXT,
    PRIMARY KEY (id_process, num_pos)
);
COMMENT ON TABLE trajectory IS 'Траектория движения экземпляров процессов';
