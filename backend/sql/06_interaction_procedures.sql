-- =====================================================================
-- 06. Процедуры взаимодействия процессов (PL/pgSQL).
-- Расширяют процедуры задания 3-1-1 (02_process_procedures.sql):
--   * общая модель предикатов (аргумент-роль, квантор, оператор сравнения);
--   * исполнитель с операторами взаимодействия при входе в состояние;
--   * назначение участников (событие «Назначение»), очередь асинхронных событий.
-- Сигнатура MAKE_DECISION сохранена — вызовы задания 3-1-1 работают без изменений.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Конструктор
-- ---------------------------------------------------------------------

-- Добавить роль взаимодействия в шаблон
CREATE OR REPLACE FUNCTION ins_role(
    p_name VARCHAR, p_kind VARCHAR, p_owner_type_pr INTEGER,
    p_class_code VARCHAR DEFAULT NULL, p_child_type_pr INTEGER DEFAULT NULL,
    p_assign_state INTEGER DEFAULT NULL, p_assign_dec INTEGER DEFAULT NULL,
    p_min INTEGER DEFAULT 1, p_max INTEGER DEFAULT 1)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
DECLARE v_class INTEGER;
BEGIN
    IF p_class_code IS NOT NULL THEN
        SELECT id INTO v_class FROM document_types WHERE code = p_class_code;
        IF v_class IS NULL THEN o_res := -1; RETURN NEXT; RETURN; END IF;
    END IF;
    SELECT 0, r.id_role INTO o_res, o_id FROM role_pr r WHERE r.name = p_name;
    IF NOT FOUND THEN
        INSERT INTO role_pr (name, kind, owner_type_pr, id_class, child_type_pr, assign_state, assign_dec, min_cnt, max_cnt)
        VALUES (p_name, p_kind, p_owner_type_pr, v_class, p_child_type_pr, p_assign_state, p_assign_dec, p_min, p_max)
        RETURNING 1, id_role INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Добавить оператор взаимодействия, выполняемый при входе в состояние
CREATE OR REPLACE FUNCTION ins_state_action(p_type_pr INTEGER, p_state INTEGER, p_num INTEGER,
                                            p_kind VARCHAR, p_role INTEGER, p_dec INTEGER)
RETURNS TABLE (o_res INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM state s WHERE s.id_type_pr = p_type_pr AND s.id_state = p_state) THEN
        o_res := -1; RETURN NEXT; RETURN;
    END IF;
    INSERT INTO state_action (id_type_pr, id_state, num_act, kind, id_role, id_dec)
    VALUES (p_type_pr, p_state, p_num, p_kind, p_role, p_dec)
    ON CONFLICT (id_type_pr, id_state, num_act)
    DO UPDATE SET kind = EXCLUDED.kind, id_role = EXCLUDED.id_role, id_dec = EXCLUDED.id_dec;
    o_res := 1;
    RETURN NEXT;
END $$;

-- Предикат общего вида: аргумент (роль), квантор, функции ТС/ТР/CHECK_ALL_PAR, оператор
CREATE OR REPLACE FUNCTION ins_predicat_ex(p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT,
                                           p_role INTEGER, p_quant VARCHAR, p_op VARCHAR)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE plpgsql AS $$
BEGIN
    SELECT 0, p.id_pred INTO o_res, o_id FROM predicat p
    WHERE p.id_state IS NOT DISTINCT FROM p_state AND p.id_dec IS NOT DISTINCT FROM p_dec
      AND p.yes_par IS NOT DISTINCT FROM p_yes_par AND p.id_role IS NOT DISTINCT FROM p_role
      AND p.quant IS NOT DISTINCT FROM p_quant AND p.op = coalesce(p_op, '=');
    IF NOT FOUND THEN
        INSERT INTO predicat (id_state, id_dec, yes_par, id_role, quant, op)
        VALUES (p_state, p_dec, p_yes_par, p_role, p_quant, coalesce(p_op, '='))
        RETURNING 1, id_pred INTO o_res, o_id;
    END IF;
    RETURN NEXT;
END $$;

-- Предикат собственного процесса (задание 3-1-1): только равенство, без роли
CREATE OR REPLACE FUNCTION ins_predicat(p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT)
RETURNS TABLE (o_res INTEGER, o_id INTEGER) LANGUAGE sql AS $$
    SELECT * FROM ins_predicat_ex(p_state, p_dec, p_yes_par, NULL, NULL, '=')
$$;

-- ---------------------------------------------------------------------
-- Вычисление предикатов и сторожевых условий
-- ---------------------------------------------------------------------

-- Последнее принятое в процессе решение (ТР участника)
CREATE OR REPLACE FUNCTION tr_last(p_id_process INTEGER)
RETURNS INTEGER LANGUAGE sql STABLE AS $$
    SELECT t.id_dec FROM trajectory t
    WHERE t.id_process = p_id_process AND t.id_dec IS NOT NULL
    ORDER BY t.num_pos DESC LIMIT 1
$$;

-- Сравнение с учетом оператора: '=' — равно, '<>' — не равно (NULL считается отличным значением)
CREATE OR REPLACE FUNCTION cmp_op(p_a INTEGER, p_b INTEGER, p_op VARCHAR)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN p_op = '<>' THEN p_a IS DISTINCT FROM p_b ELSE coalesce(p_a = p_b, FALSE) END
$$;

-- Значение предиката в позиции процесса P_ID_PROCESS при решении P_DEC.
-- Для предиката с ролью вычисляется квантор по активным участникам роли.
CREATE OR REPLACE FUNCTION eval_predicat(p_pred INTEGER, p_id_process INTEGER,
                                         p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT)
RETURNS BOOLEAN LANGUAGE plpgsql STABLE AS $$
DECLARE
    pr     predicat%ROWTYPE;
    v_cnt  INTEGER;
    v_ok   INTEGER;
BEGIN
    SELECT * INTO pr FROM predicat WHERE id_pred = p_pred;
    IF pr.id_role IS NULL THEN
        RETURN (pr.id_state IS NULL OR cmp_op(p_state, pr.id_state, pr.op))
           AND (pr.id_dec   IS NULL OR cmp_op(p_dec, pr.id_dec, pr.op))
           AND (pr.yes_par  IS NULL OR cmp_op(p_yes_par::INTEGER, pr.yes_par::INTEGER, pr.op));
    END IF;

    SELECT count(*),
           count(*) FILTER (WHERE
                (pr.id_state IS NULL OR cmp_op((SELECT c.id_state FROM cur_position(l.id_member) c), pr.id_state, pr.op))
            AND (pr.id_dec   IS NULL OR cmp_op(tr_last(l.id_member), pr.id_dec, pr.op))
            AND (pr.yes_par  IS NULL OR cmp_op(check_all_par(l.id_member)::INTEGER, pr.yes_par::INTEGER, pr.op)))
    INTO v_cnt, v_ok
    FROM proc_link l
    WHERE l.id_owner = p_id_process AND l.id_role = pr.id_role AND l.d_unlink IS NULL;

    IF pr.quant = 'ALL' THEN
        RETURN v_cnt > 0 AND v_ok = v_cnt;   -- ДляВсех: состав не пуст и условие выполнено для каждого
    END IF;
    RETURN v_ok > 0;                         -- Существует
END $$;

-- Сторожевое условие перехода в P_NEXT_STATE для экземпляра процесса (ДНФ)
CREATE OR REPLACE FUNCTION eval_guard(p_id_process INTEGER, p_type_pr INTEGER, p_next_state INTEGER,
                                      p_state INTEGER, p_dec INTEGER, p_yes_par SMALLINT)
RETURNS BOOLEAN LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT f.num_dis
        FROM formula f
        WHERE f.id_type_pr = p_type_pr AND f.id_next_state = p_next_state
        GROUP BY f.num_dis
        HAVING bool_and(eval_predicat(f.id_pred, p_id_process, p_state, p_dec, p_yes_par))
    )
$$;

-- Текстовая запись предиката для таблицы переходов
CREATE OR REPLACE FUNCTION predicat_text(p_pred INTEGER)
RETURNS TEXT LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN p.id_role IS NOT NULL THEN p.quant || '(' || r.name || '): ' ELSE '' END ||
           concat_ws(' and ',
               CASE WHEN p.id_state IS NOT NULL THEN 'TS' || p.op || p.id_state END,
               CASE WHEN p.id_dec   IS NOT NULL THEN 'TR' || p.op || p.id_dec END,
               CASE WHEN p.yes_par  IS NOT NULL THEN 'CHECK_ALL_PAR' || p.op || p.yes_par END)
    FROM predicat p LEFT JOIN role_pr r ON r.id_role = p.id_role
    WHERE p.id_pred = p_pred
$$;

-- Таблица переходов (версия с предикатами общего вида)
CREATE OR REPLACE FUNCTION read_transitions(p_type_pr INTEGER)
RETURNS TABLE (groups TEXT, id_state INTEGER, state_name VARCHAR, id_dec INTEGER, dec_name VARCHAR,
               guard TEXT, id_next_state INTEGER, next_state_name VARCHAR)
LANGUAGE sql STABLE AS $$
    WITH dis AS (
        SELECT f.id_next_state, f.num_dis,
               max(p.id_state) FILTER (WHERE p.id_role IS NULL) AS id_state,
               max(p.id_dec)   FILTER (WHERE p.id_role IS NULL) AS id_dec,
               string_agg(predicat_text(p.id_pred), ' and ' ORDER BY f.num_con) AS guard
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
-- Операторы взаимодействия при входе в состояние
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION run_state_actions(p_id_process INTEGER, p_state INTEGER, p_id_per INTEGER)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    a        RECORD;
    r        role_pr%ROWTYPE;
    v_prod   INTEGER;
    v_child  RECORD;
    v_cnt    INTEGER := 0;
BEGIN
    SELECT id_prod INTO v_prod FROM process WHERE id_process = p_id_process;
    FOR a IN SELECT sa.* FROM state_action sa JOIN process p ON p.id_type_pr = sa.id_type_pr
             WHERE p.id_process = p_id_process AND sa.id_state = p_state ORDER BY sa.num_act LOOP
        IF a.kind = 'FORK' THEN
            -- Разветвление: прежние подпроцессы роли отменяются, порождается новый подпроцесс
            SELECT * INTO r FROM role_pr WHERE id_role = a.id_role;
            UPDATE process SET d_end = clock_timestamp()
            WHERE d_end IS NULL AND id_process IN (SELECT id_member FROM proc_link
                  WHERE id_owner = p_id_process AND id_role = r.id_role AND d_unlink IS NULL);
            UPDATE proc_link SET d_unlink = clock_timestamp()
            WHERE id_owner = p_id_process AND id_role = r.id_role AND d_unlink IS NULL;
            SELECT * INTO v_child FROM ins_process(r.child_type_pr, v_prod, p_id_per);
            IF v_child.o_res <> 1 THEN
                RAISE EXCEPTION 'Разветвление по роли «%»: %', r.name, v_child.o_msg;
            END IF;
            INSERT INTO proc_link (id_owner, id_role, id_member, id_per)
            VALUES (p_id_process, r.id_role, v_child.o_id_process, p_id_per);
        ELSIF a.kind = 'SIGNAL' THEN
            -- Асинхронный сигнал участникам роли
            INSERT INTO process_event (kind, id_process, id_dec, id_src, id_role, id_per)
            SELECT 'SIGNAL', l.id_member, a.id_dec, p_id_process, a.id_role, p_id_per
            FROM proc_link l
            WHERE l.id_owner = p_id_process AND l.id_role = a.id_role AND l.d_unlink IS NULL;
        ELSE
            -- Асинхронный сигнал процессам-владельцам
            INSERT INTO process_event (kind, id_process, id_dec, id_src, id_role, id_per)
            SELECT 'SIGNAL_OWNER', l.id_owner, a.id_dec, p_id_process, l.id_role, p_id_per
            FROM proc_link l
            WHERE l.id_member = p_id_process AND l.d_unlink IS NULL;
        END IF;
        v_cnt := v_cnt + 1;
    END LOOP;
    RETURN v_cnt;
END $$;

-- ---------------------------------------------------------------------
-- Исполнитель
-- ---------------------------------------------------------------------
-- Принятие решения. P_SYSTEM = TRUE — решение поступило событием: доступ групп не
-- проверяется, разрешены системные решения (TYPE_DECISION.IS_SYSTEM = 1).
-- Коды O_RES — как в задании 3-1-1: 1, 0, -1, -2, -3, -4.
CREATE OR REPLACE FUNCTION exec_decision(p_id_process INTEGER, p_dec INTEGER, p_id_per INTEGER,
                                         p_comment TEXT, p_system BOOLEAN)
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

    IF NOT p_system THEN
        IF NOT has_access(p_id_process, p_id_per) THEN
            o_res := -2; o_msg := 'Нет доступа к текущему состоянию процесса'; RETURN NEXT; RETURN;
        END IF;
        IF (SELECT is_system FROM type_decision WHERE id_dec = p_dec) = 1 THEN
            o_res := -3; o_msg := 'Решение принимается только событием взаимодействия'; RETURN NEXT; RETURN;
        END IF;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM decision d WHERE d.id_type_pr = v_type_pr
                   AND d.id_state = v_state AND d.id_dec = p_dec) THEN
        o_res := -3; o_msg := 'Решение недопустимо в текущем состоянии'; RETURN NEXT; RETURN;
    END IF;

    v_yes_par := check_all_par(p_id_process);

    SELECT count(*), min(s.id_state) INTO v_cnt, o_id_state
    FROM state s
    WHERE s.id_type_pr = v_type_pr
      AND eval_guard(p_id_process, v_type_pr, s.id_state, v_state, p_dec, v_yes_par);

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

    UPDATE trajectory SET id_dec = p_dec, id_per = p_id_per, d_time = clock_timestamp(), comment = p_comment
    WHERE id_process = p_id_process AND num_pos = v_pos;
    INSERT INTO trajectory (id_process, num_pos, id_state, d_beg)
    VALUES (p_id_process, v_pos + 1, o_id_state, clock_timestamp());

    SELECT s.flag_end INTO v_end FROM state s WHERE s.id_type_pr = v_type_pr AND s.id_state = o_id_state;
    IF v_end = 1 THEN
        UPDATE process SET d_end = clock_timestamp() WHERE id_process = p_id_process;
    END IF;

    PERFORM run_state_actions(p_id_process, o_id_state, p_id_per);

    SELECT t.name INTO o_state_name FROM type_state t WHERE t.id_state = o_id_state;
    o_res := 1; o_msg := 'OK';
    RETURN NEXT;
END $$;

-- Пользовательское решение (сигнатура задания 3-1-1)
CREATE OR REPLACE FUNCTION make_decision(p_id_process INTEGER, p_dec INTEGER, p_id_per INTEGER,
                                         p_comment TEXT DEFAULT NULL)
RETURNS TABLE (o_res INTEGER, o_id_state INTEGER, o_state_name VARCHAR, o_msg VARCHAR)
LANGUAGE sql AS $$
    SELECT * FROM exec_decision(p_id_process, p_dec, p_id_per, p_comment, FALSE)
$$;

-- Решения, доступные пользователю (без системных)
CREATE OR REPLACE FUNCTION available_decisions(p_id_process INTEGER, p_id_per INTEGER)
RETURNS TABLE (id_dec INTEGER, code VARCHAR, name VARCHAR) LANGUAGE sql STABLE AS $$
    SELECT td.id_dec, td.code, td.name
    FROM process p
    CROSS JOIN LATERAL cur_position(p.id_process) c
    JOIN decision d ON d.id_type_pr = p.id_type_pr AND d.id_state = c.id_state
    JOIN type_decision td ON td.id_dec = d.id_dec
    WHERE p.id_process = p_id_process AND p.d_end IS NULL AND td.is_system = 0
      AND has_access(p_id_process, p_id_per)
    ORDER BY td.id_dec
$$;

-- ---------------------------------------------------------------------
-- Событие «Назначение»: включить процесс-участник в роль процесса-владельца.
--   1 — назначено (участнику поставлено в очередь решение роли ASSIGN_DEC);
--  -1 — роль не найдена / не роль назначения / не тот шаблон владельца;
--  -2 — владелец завершен или не в состоянии назначения;
--  -3 — участник не найден, завершен или не того класса;
--  -4 — участник уже включен в эту роль;
--  -5 — превышено MAX_CNT;
--  -6 — состояние участника не допускает решения ASSIGN_DEC.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assign_member(p_owner INTEGER, p_role INTEGER, p_member INTEGER, p_id_per INTEGER)
RETURNS TABLE (o_res INTEGER, o_id_link INTEGER, o_msg VARCHAR) LANGUAGE plpgsql AS $$
DECLARE
    r        role_pr%ROWTYPE;
    v_owner  process%ROWTYPE;
    v_member process%ROWTYPE;
    v_class  INTEGER;
BEGIN
    SELECT * INTO r FROM role_pr WHERE id_role = p_role;
    SELECT * INTO v_owner FROM process WHERE id_process = p_owner FOR UPDATE;
    IF r.id_role IS NULL OR r.kind <> 'MEMBER' OR v_owner.id_type_pr IS DISTINCT FROM r.owner_type_pr THEN
        o_res := -1; o_msg := 'Роль назначения не найдена для шаблона владельца'; RETURN NEXT; RETURN;
    END IF;
    IF v_owner.d_end IS NOT NULL OR
       (r.assign_state IS NOT NULL AND (SELECT c.id_state FROM cur_position(p_owner) c) <> r.assign_state) THEN
        o_res := -2; o_msg := 'Назначение возможно только в состоянии «' ||
            coalesce((SELECT name FROM type_state WHERE id_state = r.assign_state), '?') || '»';
        RETURN NEXT; RETURN;
    END IF;
    SELECT * INTO v_member FROM process WHERE id_process = p_member;
    SELECT dr.document_type_id INTO v_class FROM document_requests dr WHERE dr.id = v_member.id_prod;
    IF v_member.id_process IS NULL OR v_member.d_end IS NOT NULL OR p_member = p_owner
       OR (r.id_class IS NOT NULL AND v_class <> r.id_class) THEN
        o_res := -3; o_msg := 'Участник не найден, завершен или не соответствует классу роли'; RETURN NEXT; RETURN;
    END IF;
    IF EXISTS (SELECT 1 FROM proc_link WHERE id_role = p_role AND id_member = p_member AND d_unlink IS NULL) THEN
        o_res := -4; o_msg := 'Участник уже включен в роль «' || r.name || '»'; RETURN NEXT; RETURN;
    END IF;
    IF (SELECT count(*) FROM proc_link WHERE id_owner = p_owner AND id_role = p_role AND d_unlink IS NULL) >= r.max_cnt THEN
        o_res := -5; o_msg := 'Превышено допустимое число участников роли'; RETURN NEXT; RETURN;
    END IF;
    IF r.assign_dec IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM decision d JOIN cur_position(p_member) c ON c.id_state = d.id_state
        WHERE d.id_type_pr = v_member.id_type_pr AND d.id_dec = r.assign_dec) THEN
        o_res := -6; o_msg := 'Состояние участника не допускает решения «' ||
            (SELECT name FROM type_decision WHERE id_dec = r.assign_dec) || '»';
        RETURN NEXT; RETURN;
    END IF;

    INSERT INTO proc_link (id_owner, id_role, id_member, id_per) VALUES (p_owner, p_role, p_member, p_id_per)
    RETURNING id_link INTO o_id_link;
    IF r.assign_dec IS NOT NULL THEN
        INSERT INTO process_event (kind, id_process, id_dec, id_src, id_role, id_per)
        VALUES ('ASSIGN', p_member, r.assign_dec, p_owner, p_role, p_id_per);
    END IF;
    o_res := 1; o_msg := 'OK';
    RETURN NEXT;
END $$;

-- Обработка очереди асинхронных событий. Каждое событие выполняется в собственной
-- подтранзакции: ошибка получателя не отменяет действия отправителя, а фиксируется
-- в событии. События, порожденные обработкой, обрабатываются в том же вызове.
CREATE OR REPLACE FUNCTION dispatch_events(p_limit INTEGER DEFAULT 100)
RETURNS TABLE (o_id_event INTEGER, o_id_process INTEGER, o_id_prod INTEGER, o_res INTEGER, o_msg VARCHAR)
LANGUAGE plpgsql AS $$
DECLARE
    e      process_event%ROWTYPE;
    v_res  INTEGER;
    v_msg  VARCHAR;
    v_n    INTEGER := 0;
BEGIN
    LOOP
        SELECT * INTO e FROM process_event WHERE d_done IS NULL ORDER BY id_event LIMIT 1 FOR UPDATE SKIP LOCKED;
        EXIT WHEN NOT FOUND OR v_n >= p_limit;
        BEGIN
            SELECT x.o_res, x.o_msg INTO v_res, v_msg FROM exec_decision(e.id_process, e.id_dec, e.id_per,
                'Событие №' || e.id_event || ' (' || e.kind || ') от процесса №' || coalesce(e.id_src::TEXT, '?'), TRUE) x;
        EXCEPTION WHEN OTHERS THEN
            v_res := -9; v_msg := left(SQLERRM, 255);   -- ошибка получателя фиксируется в событии
        END;
        UPDATE process_event SET d_done = clock_timestamp(), o_res = v_res, o_msg = v_msg
        WHERE id_event = e.id_event;
        o_id_event := e.id_event; o_id_process := e.id_process; o_res := v_res; o_msg := v_msg;
        SELECT id_prod INTO o_id_prod FROM process WHERE id_process = e.id_process;
        RETURN NEXT;
        v_n := v_n + 1;
    END LOOP;
END $$;

-- Выбор шаблона для класса объектов: шаблоны подпроцессов (порождаемые FORK) не выбираются
CREATE OR REPLACE FUNCTION find_type_process(p_class INTEGER)
RETURNS INTEGER LANGUAGE sql STABLE AS $$
    SELECT t.id_type_pr FROM type_process t
    WHERE t.is_template = 1 AND (t.id_class = p_class OR t.id_class IS NULL)
      AND NOT EXISTS (SELECT 1 FROM role_pr r WHERE r.child_type_pr = t.id_type_pr)
    ORDER BY (t.id_class IS NULL), t.id_type_pr
    LIMIT 1
$$;

-- Основной процесс объекта (не являющийся подпроцессом другого процесса)
CREATE OR REPLACE FUNCTION main_process(p_id_prod INTEGER)
RETURNS INTEGER LANGUAGE sql STABLE AS $$
    SELECT p.id_process FROM process p
    WHERE p.id_prod = p_id_prod
      AND NOT EXISTS (SELECT 1 FROM proc_link l JOIN role_pr r ON r.id_role = l.id_role
                      WHERE l.id_member = p.id_process AND r.kind = 'SUBPROCESS')
    ORDER BY p.id_process DESC LIMIT 1
$$;

-- Связи процесса: участники (direction = 'member') и владельцы (direction = 'owner')
CREATE OR REPLACE FUNCTION read_links(p_id_process INTEGER)
RETURNS TABLE (direction VARCHAR, id_link INTEGER, role_name VARCHAR, role_kind VARCHAR, id_process INTEGER,
               id_prod INTEGER, template_name VARCHAR, state_name VARCHAR, d_link TIMESTAMPTZ, d_unlink TIMESTAMPTZ)
LANGUAGE sql STABLE AS $$
    SELECT 'member'::VARCHAR, l.id_link, r.name, r.kind, l.id_member, p.id_prod, t.name, s.name, l.d_link, l.d_unlink
    FROM proc_link l JOIN role_pr r ON r.id_role = l.id_role
    JOIN process p ON p.id_process = l.id_member JOIN type_process t ON t.id_type_pr = p.id_type_pr
    CROSS JOIN LATERAL cur_position(l.id_member) c JOIN type_state s ON s.id_state = c.id_state
    WHERE l.id_owner = p_id_process
    UNION ALL
    SELECT 'owner'::VARCHAR, l.id_link, r.name, r.kind, l.id_owner, p.id_prod, t.name, s.name, l.d_link, l.d_unlink
    FROM proc_link l JOIN role_pr r ON r.id_role = l.id_role
    JOIN process p ON p.id_process = l.id_owner JOIN type_process t ON t.id_type_pr = p.id_type_pr
    CROSS JOIN LATERAL cur_position(l.id_owner) c JOIN type_state s ON s.id_state = c.id_state
    WHERE l.id_member = p_id_process
    ORDER BY 1, 2
$$;

-- События, отправленные процессом или полученные им
CREATE OR REPLACE FUNCTION read_events(p_id_process INTEGER)
RETURNS TABLE (id_event INTEGER, kind VARCHAR, id_src INTEGER, id_process INTEGER, dec_name VARCHAR,
               d_create TIMESTAMPTZ, d_done TIMESTAMPTZ, o_res INTEGER, o_msg VARCHAR)
LANGUAGE sql STABLE AS $$
    SELECT e.id_event, e.kind, e.id_src, e.id_process, d.name, e.d_create, e.d_done, e.o_res, e.o_msg
    FROM process_event e JOIN type_decision d ON d.id_dec = e.id_dec
    WHERE e.id_process = p_id_process OR e.id_src = p_id_process
    ORDER BY e.id_event
$$;
