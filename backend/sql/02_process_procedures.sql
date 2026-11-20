-- =====================================================================
-- 02. Процедуры конструктора и исполнителя процессов (PL/pgSQL).
-- Процедуры-«справочники» возвращают O_RES:
--    1 — запись создана, 0 — запись уже существует (возвращается её ID),
--   <0 — ошибка (см. O_MSG).
-- Вызов в стиле selectable-процедур Firebird:  SELECT * FROM ins_decision(...);
-- =====================================================================

-- ---------------------------------------------------------------------
-- Конструктор: справочники
-- ---------------------------------------------------------------------

-- Добавить типовое состояние
CREATE OR REPLACE FUNCTION ins_type_state(p_name VARCHAR, p_sh_name VARCHAR)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    SELECT 0, t.id_state INTO o_res, o_id FROM type_state t WHERE t.name = p_name;
    IF NOT FOUND THEN
        INSERT INTO type_state (name, sh_name) VALUES (p_name, p_sh_name) RETURNING 1, id_state INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Добавить типовое решение (заполнение TYPE_DECISION)
CREATE OR REPLACE FUNCTION ins_decision(p_name VARCHAR, p_sh_name VARCHAR, p_code VARCHAR)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    SELECT 0, t.id_dec INTO o_res, o_id FROM type_decision t WHERE t.name = p_name OR t.code = p_code;
    IF NOT FOUND THEN
        INSERT INTO type_decision (name, sh_name, code) VALUES (p_name, p_sh_name, p_code)
        RETURNING 1, id_dec INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Добавить группу пользователей, связанную с ролью
CREATE OR REPLACE FUNCTION ins_gr_person(p_name VARCHAR, p_role_name VARCHAR)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    SELECT 0, g.id_gr INTO o_res, o_id FROM gr_person g WHERE g.name = p_name;
    IF NOT FOUND THEN
        INSERT INTO gr_person (name, role_name) VALUES (p_name, p_role_name) RETURNING 1, id_gr INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Добавить/обновить ограничение на параметр класса объектов
CREATE OR REPLACE FUNCTION ins_class_param(
    p_class_code VARCHAR, p_par_name VARCHAR, p_kind VARCHAR,
    p_required SMALLINT DEFAULT 1, p_min NUMERIC DEFAULT NULL, p_max NUMERIC DEFAULT NULL)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
DECLARE v_class INTEGER;
BEGIN
    SELECT id INTO v_class FROM document_types WHERE code = p_class_code;
    IF v_class IS NULL THEN o_res := -1; RETURN NEXT; RETURN; END IF;
    SELECT 0, c.id_par INTO o_res, o_id FROM class_param c WHERE c.id_class = v_class AND c.par_name = p_par_name;
    IF FOUND THEN
        UPDATE class_param SET par_kind = p_kind, required = p_required, min_val = p_min, max_val = p_max WHERE id_par = o_id;
    ELSE
        INSERT INTO class_param (id_class, par_name, par_kind, required, min_val, max_val)
        VALUES (v_class, p_par_name, p_kind, p_required, p_min, p_max) RETURNING 1, id_par INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- ---------------------------------------------------------------------
-- Конструктор: классификатор и шаблоны процессов
-- ---------------------------------------------------------------------

-- Добавить узел классификатора (p_is_template = 0) или шаблон процесса (1)
CREATE OR REPLACE FUNCTION ins_type_process(
    p_name VARCHAR, p_parent INTEGER, p_class_code VARCHAR DEFAULT NULL,
    p_n INTEGER DEFAULT 1, p_is_template SMALLINT DEFAULT 1, p_descr TEXT DEFAULT NULL)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
DECLARE v_class INTEGER;
BEGIN
    IF p_class_code IS NOT NULL THEN
        SELECT id INTO v_class FROM document_types WHERE code = p_class_code;
        IF v_class IS NULL THEN o_res := -1; RETURN NEXT; RETURN; END IF;
    END IF;
    SELECT 0, t.id_type_pr INTO o_res, o_id FROM type_process t WHERE t.name = p_name;
    IF NOT FOUND THEN
        INSERT INTO type_process (name, parent_id, id_class, n, is_template, descr)
        VALUES (p_name, p_parent, v_class, p_n, p_is_template, p_descr)
        RETURNING 1, id_type_pr INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Включить состояние в шаблон. Начальное состояние в шаблоне может быть только одно.
CREATE OR REPLACE FUNCTION ins_state(p_type_pr INTEGER, p_state INTEGER,
                                     p_flag_beg SMALLINT DEFAULT 0, p_flag_end SMALLINT DEFAULT 0)
RETURNS TABLE (o_res INTEGER, o_msg VARCHAR) LANGUAGE plpgsql AS $$
BEGIN
    IF p_flag_beg = 1 AND EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr
                                  AND s.flag_beg = 1 AND s.id_state <> p_state) THEN
        o_res := -1; o_msg := 'В шаблоне уже есть начальное состояние'; RETURN NEXT; RETURN;
    END IF;
    IF EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr AND s.id_state = p_state) THEN
        o_res := 0; o_msg := 'Состояние уже включено в шаблон';
    ELSE
        INSERT INTO state (id_type_pr, id_state, flag_beg, flag_end) VALUES (p_type_pr, p_state, p_flag_beg, p_flag_end);
        o_res := 1; o_msg := 'OK';
    END IF;
    RETURN NEXT;
END $$;

-- Добавить допустимое решение в состояние шаблона
CREATE OR REPLACE FUNCTION ins_state_decision(p_type_pr INTEGER, p_state INTEGER, p_dec INTEGER)
RETURNS TABLE (o_res INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr AND s.id_state = p_state) THEN
        o_res := -1; RETURN NEXT; RETURN;
    END IF;
    INSERT INTO decision (id_type_pr, id_state, id_dec) VALUES (p_type_pr, p_state, p_dec) ON CONFLICT DO NOTHING;
    o_res := CASE WHEN FOUND THEN 1 ELSE 0 END;
    RETURN NEXT;
END $$;

-- Предоставить группе доступ к состоянию шаблона
CREATE OR REPLACE FUNCTION ins_access_state(p_type_pr INTEGER, p_state INTEGER, p_gr INTEGER)
RETURNS TABLE (o_res INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr AND s.id_state = p_state) THEN
        o_res := -1; RETURN NEXT; RETURN;
    END IF;
    INSERT INTO access_state (id_type_pr, id_state, id_gr) VALUES (p_type_pr, p_state, p_gr) ON CONFLICT DO NOTHING;
    o_res := CASE WHEN FOUND THEN 1 ELSE 0 END;
    RETURN NEXT;
END $$;

-- Найти или создать предикат (тройка ID_STATE, ID_DEC, YES_PAR)
CREATE OR REPLACE FUNCTION ins_predicat(p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    SELECT 0, p.id_pred INTO o_res, o_id FROM predicat p
    WHERE p.id_state IS NOT DISTINCT FROM p_state
      AND p.id_dec IS NOT DISTINCT FROM p_dec
      AND p.yes_par IS NOT DISTINCT FROM p_yes_par;
    IF NOT FOUND THEN
        INSERT INTO predicat (id_state, id_dec, yes_par) VALUES (p_state, p_dec, p_yes_par)
        RETURNING 1, id_pred INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Добавить предикат в конъюнкцию NUM_DIS сторожевого условия перехода в P_NEXT_STATE
CREATE OR REPLACE FUNCTION ins_formula(p_type_pr INTEGER, p_next_state INTEGER,
                                       p_num_dis INTEGER, p_num_con INTEGER, p_pred INTEGER)
RETURNS TABLE (o_res INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr AND s.id_state = p_next_state) THEN
        o_res := -1; RETURN NEXT; RETURN;
    END IF;
    INSERT INTO formula (id_type_pr, id_next_state, num_dis, num_con, id_pred)
    VALUES (p_type_pr, p_next_state, p_num_dis, p_num_con, p_pred)
    ON CONFLICT (id_type_pr, id_next_state, num_dis, num_con) DO UPDATE SET id_pred = EXCLUDED.id_pred;
    o_res := 1;
    RETURN NEXT;
END $$;

-- Сформировать новый шаблон по прототипу: копируются состояния, решения,
-- права доступа и сторожевые условия. Новый шаблон ссылается на прототип (PROTO_PROCESS).
CREATE OR REPLACE FUNCTION copy_type_process(p_src INTEGER, p_name VARCHAR, p_class_code VARCHAR DEFAULT NULL)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
DECLARE v_class INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM type_process WHERE id_type_pr = p_src AND is_template = 1) THEN
        o_res := -1; RETURN NEXT; RETURN;
    END IF;
    IF EXISTS (SELECT 1 FROM type_process WHERE name = p_name) THEN
        o_res := -2; RETURN NEXT; RETURN;
    END IF;
    IF p_class_code IS NOT NULL THEN
        SELECT id INTO v_class FROM document_types WHERE code = p_class_code;
    END IF;
    INSERT INTO type_process (name, parent_id, id_class, proto_process, n, is_template, descr)
    SELECT p_name, parent_id, v_class, p_src, n, 1, 'Скопирован из шаблона «' || name || '»'
    FROM type_process WHERE id_type_pr = p_src
    RETURNING id_type_pr INTO o_id;

    INSERT INTO state (id_type_pr, id_state, flag_beg, flag_end)
        SELECT o_id, id_state, flag_beg, flag_end FROM state WHERE id_type_pr = p_src;
    INSERT INTO decision (id_type_pr, id_state, id_dec)
        SELECT o_id, id_state, id_dec FROM decision WHERE id_type_pr = p_src;
    INSERT INTO access_state (id_type_pr, id_state, id_gr)
        SELECT o_id, id_state, id_gr FROM access_state WHERE id_type_pr = p_src;
    INSERT INTO formula (id_type_pr, id_next_state, num_dis, num_con, id_pred)
        SELECT o_id, id_next_state, num_dis, num_con, id_pred FROM formula WHERE id_type_pr = p_src;
    o_res := 1;
    RETURN NEXT;
END $$;

-- Выбор шаблона для класса объектов: шаблон данного класса,
-- иначе общий шаблон (ID_CLASS IS NULL) с минимальным идентификатором.
CREATE OR REPLACE FUNCTION find_type_process(p_class INTEGER)
RETURNS INTEGER LANGUAGE sql STABLE AS $$
    SELECT id_type_pr FROM type_process
    WHERE is_template = 1 AND (id_class = p_class OR id_class IS NULL)
    ORDER BY (id_class IS NULL), id_type_pr
    LIMIT 1
$$;

-- Таблица переходов шаблона (для отчета/проверки):
-- группы доступа, состояние, решение, номер предиката-конъюнкции, следующее состояние
CREATE OR REPLACE FUNCTION read_transitions(p_type_pr INTEGER)
RETURNS TABLE (groups TEXT, id_state INTEGER, state_name VARCHAR, id_dec INTEGER, dec_name VARCHAR,
               guard TEXT, id_next_state INTEGER, next_state_name VARCHAR)
LANGUAGE sql STABLE AS $$
    WITH dis AS (
        SELECT f.id_next_state, f.num_dis,
               max(p.id_state) AS id_state, max(p.id_dec) AS id_dec,
               string_agg(
                   concat_ws(' and ',
                       CASE WHEN p.id_state IS NOT NULL THEN 'TS=' || p.id_state END,
                       CASE WHEN p.id_dec   IS NOT NULL THEN 'TR=' || p.id_dec END,
                       CASE WHEN p.yes_par  IS NOT NULL THEN 'CHECK_ALL_PAR=' || p.yes_par END),
                   ' and ' ORDER BY f.num_con) AS guard
        FROM formula f JOIN predicat p ON p.id_pred = f.id_pred
        WHERE f.id_type_pr = p_type_pr
        GROUP BY f.id_next_state, f.num_dis
    )
    SELECT (SELECT string_agg(a.id_gr::TEXT, ', ' ORDER BY a.id_gr) FROM access_state a
            WHERE a.id_type_pr = p_type_pr AND a.id_state = dis.id_state),
           dis.id_state, s.name, dis.id_dec, d.name, dis.guard, dis.id_next_state, n.name
    FROM dis
    LEFT JOIN type_state s ON s.id_state = dis.id_state
    LEFT JOIN type_decision d ON d.id_dec = dis.id_dec
    JOIN type_state n ON n.id_state = dis.id_next_state
    ORDER BY dis.id_state, dis.id_dec
$$;

-- ---------------------------------------------------------------------
-- Исполнитель процессов
-- ---------------------------------------------------------------------

-- Контроль значений параметров объекта процесса по ограничениям CLASS_PARAM.
-- Возвращает 1, если все ограничения выполнены, иначе 0.
CREATE OR REPLACE FUNCTION check_all_par(p_id_process INTEGER)
RETURNS SMALLINT LANGUAGE plpgsql STABLE AS $$
DECLARE
    v_req   INTEGER;
    v_class INTEGER;
    r       RECORD;
    v_val   TEXT;
BEGIN
    SELECT dr.id, dr.document_type_id INTO v_req, v_class
    FROM process p JOIN document_requests dr ON dr.id = p.id_prod
    WHERE p.id_process = p_id_process;
    IF v_req IS NULL THEN RETURN 0; END IF;

    FOR r IN SELECT * FROM class_param WHERE id_class = v_class LOOP
        IF r.par_kind = 'file' THEN
            IF r.required = 1 AND NOT EXISTS (SELECT 1 FROM attached_files WHERE request_id = v_req) THEN
                RETURN 0;
            END IF;
            CONTINUE;
        END IF;

        SELECT btrim(field_value) INTO v_val FROM request_fields
        WHERE request_id = v_req AND field_name = r.par_name;

        IF coalesce(v_val, '') = '' THEN
            IF r.required = 1 THEN RETURN 0; END IF;
            CONTINUE;
        END IF;

        IF r.par_kind = 'date' AND v_val !~ '^\d{4}-\d{2}-\d{2}$' THEN
            RETURN 0;
        ELSIF r.par_kind = 'number' THEN
            IF v_val !~ '^-?\d+(\.\d+)?$' THEN RETURN 0; END IF;
            IF r.min_val IS NOT NULL AND v_val::NUMERIC < r.min_val THEN RETURN 0; END IF;
            IF r.max_val IS NOT NULL AND v_val::NUMERIC > r.max_val THEN RETURN 0; END IF;
        END IF;
    END LOOP;
    RETURN 1;
END $$;

-- Объявление нового процесса для объекта: создается экземпляр по шаблону
-- и первая позиция траектории в начальном состоянии шаблона.
--   o_res = 1 — создан; -1 — шаблон не найден / нет начального состояния;
--   -2 — превышено ограничение N на число экземпляров для объекта.
CREATE OR REPLACE FUNCTION ins_process(p_type_pr INTEGER, p_id_prod INTEGER, p_id_per INTEGER)
RETURNS TABLE (o_res INTEGER, o_id_process INTEGER, o_msg VARCHAR) LANGUAGE plpgsql AS $$
DECLARE
    v_n     INTEGER;
    v_beg   INTEGER;
BEGIN
    SELECT n INTO v_n FROM type_process WHERE id_type_pr = p_type_pr AND is_template = 1;
    SELECT s.id_state INTO v_beg FROM state s WHERE s.id_type_pr = p_type_pr AND s.flag_beg = 1;
    IF v_n IS NULL OR v_beg IS NULL THEN
        o_res := -1; o_msg := 'Шаблон процесса не найден или не имеет начального состояния'; RETURN NEXT; RETURN;
    END IF;
    IF (SELECT count(*) FROM process WHERE id_type_pr = p_type_pr AND id_prod = p_id_prod) >= v_n THEN
        o_res := -2; o_msg := 'Превышено допустимое число экземпляров процесса для объекта'; RETURN NEXT; RETURN;
    END IF;

    INSERT INTO process (id_type_pr, id_prod, id_per) VALUES (p_type_pr, p_id_prod, p_id_per)
    RETURNING id_process INTO o_id_process;
    INSERT INTO trajectory (id_process, num_pos, id_state) VALUES (o_id_process, 1, v_beg);
    o_res := 1; o_msg := 'OK';
    RETURN NEXT;
END $$;

-- Текущая (открытая) позиция траектории процесса
CREATE OR REPLACE FUNCTION cur_position(p_id_process INTEGER)
RETURNS TABLE (num_pos INTEGER, id_state INTEGER) LANGUAGE sql STABLE AS $$
    SELECT t.num_pos, t.id_state FROM trajectory t
    WHERE t.id_process = p_id_process
    ORDER BY t.num_pos DESC LIMIT 1
$$;

-- Есть ли у пользователя доступ к текущему состоянию процесса (через группы его роли)
CREATE OR REPLACE FUNCTION has_access(p_id_process INTEGER, p_id_per INTEGER)
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1
        FROM process p
        CROSS JOIN LATERAL cur_position(p.id_process) c
        JOIN access_state a ON a.id_type_pr = p.id_type_pr AND a.id_state = c.id_state
        JOIN gr_person g ON g.id_gr = a.id_gr
        JOIN roles r ON r.name = g.role_name
        JOIN users u ON u.role_id = r.id
        WHERE p.id_process = p_id_process AND u.id = p_id_per AND u.is_active
    )
$$;

-- Решения, которые пользователь может принять в текущем состоянии процесса
CREATE OR REPLACE FUNCTION available_decisions(p_id_process INTEGER, p_id_per INTEGER)
RETURNS TABLE (id_dec INTEGER, code VARCHAR, name VARCHAR) LANGUAGE sql STABLE AS $$
    SELECT td.id_dec, td.code, td.name
    FROM process p
    CROSS JOIN LATERAL cur_position(p.id_process) c
    JOIN decision d ON d.id_type_pr = p.id_type_pr AND d.id_state = c.id_state
    JOIN type_decision td ON td.id_dec = d.id_dec
    WHERE p.id_process = p_id_process AND p.d_end IS NULL AND has_access(p_id_process, p_id_per)
    ORDER BY td.id_dec
$$;

-- Вычисление сторожевого условия перехода в P_NEXT_STATE:
-- истинно, если найдется конъюнкция, все предикаты которой истинны.
CREATE OR REPLACE FUNCTION eval_guard(p_type_pr INTEGER, p_next_state INTEGER,
                                      p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT)
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT f.num_dis
        FROM formula f JOIN predicat p ON p.id_pred = f.id_pred
        WHERE f.id_type_pr = p_type_pr AND f.id_next_state = p_next_state
        GROUP BY f.num_dis
        HAVING bool_and(
               (p.id_state IS NULL OR p.id_state = p_state)
           AND (p.id_dec   IS NULL OR p.id_dec   = p_dec)
           AND (p.yes_par  IS NULL OR p.yes_par  = p_yes_par))
    )
$$;

-- Исполнение: принятие решения P_DEC сотрудником P_ID_PER в текущем состоянии процесса.
-- Проверяются доступ к состоянию, допустимость решения, вычисляются сторожевые условия;
-- текущая позиция закрывается, создается новая позиция в следующем состоянии.
--   o_res =  1 — переход выполнен
--   o_res =  0 — сторожевые условия не выполнены (переход невозможен)
--   o_res = -1 — процесс не найден или завершен
--   o_res = -2 — нет доступа к состоянию
--   o_res = -3 — решение недопустимо в текущем состоянии
--   o_res = -4 — неоднозначный переход (истинны условия для нескольких состояний)
CREATE OR REPLACE FUNCTION make_decision(p_id_process INTEGER, p_dec INTEGER, p_id_per INTEGER,
                                         p_comment TEXT DEFAULT NULL)
RETURNS TABLE (o_res INTEGER, o_id_state INTEGER, o_state_name VARCHAR, o_msg VARCHAR)
LANGUAGE plpgsql AS $$
DECLARE
    v_type_pr  INTEGER;
    v_pos      INTEGER;
    v_state    INTEGER;
    v_yes_par  SMALLINT;
    v_cnt      INTEGER;
    v_end      SMALLINT;
BEGIN
    SELECT p.id_type_pr INTO v_type_pr FROM process p
    WHERE p.id_process = p_id_process AND p.d_end IS NULL
    FOR UPDATE;
    IF v_type_pr IS NULL THEN
        o_res := -1; o_msg := 'Процесс не найден или завершен'; RETURN NEXT; RETURN;
    END IF;

    SELECT c.num_pos, c.id_state INTO v_pos, v_state FROM cur_position(p_id_process) c;
    o_id_state := v_state;

    IF NOT has_access(p_id_process, p_id_per) THEN
        o_res := -2; o_msg := 'Нет доступа к текущему состоянию процесса'; RETURN NEXT; RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM decision d WHERE d.id_type_pr = v_type_pr
                   AND d.id_state = v_state AND d.id_dec = p_dec) THEN
        o_res := -3; o_msg := 'Решение недопустимо в текущем состоянии'; RETURN NEXT; RETURN;
    END IF;

    v_yes_par := check_all_par(p_id_process);

    SELECT count(*), min(s.id_state) INTO v_cnt, o_id_state
    FROM state s
    WHERE s.id_type_pr = v_type_pr AND eval_guard(v_type_pr, s.id_state, v_state, p_dec, v_yes_par);

    IF v_cnt = 0 THEN
        o_res := 0; o_id_state := v_state;
        o_msg := CASE WHEN v_yes_par = 0
                      THEN 'Переход невозможен: параметры объекта не прошли контроль'
                      ELSE 'Переход невозможен: сторожевые условия не выполнены' END;
        RETURN NEXT; RETURN;
    ELSIF v_cnt > 1 THEN
        o_res := -4; o_id_state := v_state; o_msg := 'Неоднозначный переход: проверьте сторожевые условия шаблона';
        RETURN NEXT; RETURN;
    END IF;

    -- clock_timestamp(): реальное время решения даже внутри одной транзакции
    UPDATE trajectory SET id_dec = p_dec, id_per = p_id_per, d_time = clock_timestamp(), comment = p_comment
    WHERE id_process = p_id_process AND num_pos = v_pos;
    INSERT INTO trajectory (id_process, num_pos, id_state, d_beg)
    VALUES (p_id_process, v_pos + 1, o_id_state, clock_timestamp());

    SELECT s.flag_end INTO v_end FROM state s WHERE s.id_type_pr = v_type_pr AND s.id_state = o_id_state;
    IF v_end = 1 THEN
        UPDATE process SET d_end = clock_timestamp() WHERE id_process = p_id_process;
    END IF;

    SELECT t.name INTO o_state_name FROM type_state t WHERE t.id_state = o_id_state;
    o_res := 1; o_msg := 'OK';
    RETURN NEXT;
END $$;

-- Чтение траектории процесса
CREATE OR REPLACE FUNCTION read_trajectory(p_id_process INTEGER)
RETURNS TABLE (num_pos INTEGER, id_state INTEGER, state_name VARCHAR, id_dec INTEGER, dec_name VARCHAR,
               id_per INTEGER, person VARCHAR, d_beg TIMESTAMPTZ, d_time TIMESTAMPTZ, comment TEXT)
LANGUAGE sql STABLE AS $$
    SELECT t.num_pos, t.id_state, s.name, t.id_dec, d.name, t.id_per, u.email, t.d_beg, t.d_time, t.comment
    FROM trajectory t
    JOIN type_state s ON s.id_state = t.id_state
    LEFT JOIN type_decision d ON d.id_dec = t.id_dec
    LEFT JOIN users u ON u.id = t.id_per
    WHERE t.id_process = p_id_process
    ORDER BY t.num_pos
$$;
