-- =====================================================================
-- 04. Тестирование процедур конструктора и исполнителя процессов.
-- Запуск (после alembic upgrade head и python -m app.db.seed):
--   docker exec -i vlk-oil-postgres psql -U vlk_oil -d vlk_oil_hr < sql/04_process_tests.sql
-- Сценарий выполняется в транзакции и откатывается (ROLLBACK в конце),
-- чтобы не оставлять тестовых заявок. Для скриншотов можно заменить на COMMIT.
-- =====================================================================
\pset pager off
\set ON_ERROR_STOP on
\set ECHO queries
BEGIN;

\echo '=== 1. Справочники ==='
\echo '--- Повторное добавление решения: o_res = 0 (запись уже существует)'
SELECT * FROM ins_decision('Взять на проверку', 'Взять', 'take');
\echo '--- Типовые состояния'
SELECT * FROM type_state ORDER BY id_state;
\echo '--- Типовые решения'
SELECT * FROM type_decision ORDER BY id_dec;
\echo '--- Группы пользователей'
SELECT * FROM gr_person ORDER BY id_gr;

\echo '=== 2. Классификатор и шаблоны процессов ==='
SELECT id_type_pr, name, parent_id, id_class, base_process, proto_process, n, is_template FROM type_process ORDER BY id_type_pr;
SELECT id_type_pr AS t1 FROM type_process WHERE name = 'Согласование кадровой заявки с приказом' \gset
SELECT id_type_pr AS t2 FROM type_process WHERE name = 'Регистрация листка нетрудоспособности' \gset
\echo '--- Состав состояний шаблона 1'
SELECT s.id_state, ts.name, s.flag_beg, s.flag_end FROM state s JOIN type_state ts USING (id_state)
WHERE s.id_type_pr = :t1 ORDER BY s.id_state;
\echo '--- Допустимые решения шаблона 1'
SELECT d.id_state, ts.name AS state_name, d.id_dec, td.name AS dec_name
FROM decision d JOIN type_state ts USING (id_state) JOIN type_decision td USING (id_dec)
WHERE d.id_type_pr = :t1 ORDER BY d.id_state, d.id_dec;
\echo '--- Доступ к состояниям шаблона 1'
SELECT a.id_state, ts.name, a.id_gr, g.name AS group_name
FROM access_state a JOIN type_state ts USING (id_state) JOIN gr_person g USING (id_gr)
WHERE a.id_type_pr = :t1 ORDER BY a.id_state, a.id_gr;
\echo '--- Предикаты'
SELECT * FROM predicat ORDER BY id_pred;
\echo '--- Формулы (ДНФ) шаблона 1'
SELECT * FROM formula WHERE id_type_pr = :t1 ORDER BY id_next_state, num_dis, num_con;
\echo '--- Таблица переходов шаблона 1 (данные для тестирования переходов)'
SELECT * FROM read_transitions(:t1);
\echo '--- Таблица переходов шаблона 2'
SELECT * FROM read_transitions(:t2);
\echo '--- Выбор шаблона по классу: отпуск -> шаблон 1, больничный -> шаблон 2'
SELECT dt.code, find_type_process(dt.id) AS id_type_pr FROM document_types dt ORDER BY dt.id;

\echo '=== 3. Формирование шаблона по прототипу ==='
SELECT * FROM copy_type_process(:t1, 'Тест: копия шаблона согласования', NULL);
SELECT * FROM copy_type_process(:t1, 'Тест: копия шаблона согласования', NULL);  -- o_res = -2, дубль имени
SELECT t.name, t.proto_process, (SELECT count(*) FROM state s WHERE s.id_type_pr = t.id_type_pr) AS states,
       (SELECT count(*) FROM formula f WHERE f.id_type_pr = t.id_type_pr) AS formulas
FROM type_process t WHERE t.name LIKE 'Тест:%';

\echo '=== 4. Объявление нового процесса для объекта ==='
SELECT u.id AS emp FROM users u WHERE u.email = 'employee@vlk-oil.ru' \gset
SELECT u.id AS hr  FROM users u WHERE u.email = 'hr@vlk-oil.ru' \gset
SELECT u.id AS mng FROM users u WHERE u.email = 'manager@vlk-oil.ru' \gset
SELECT id AS vac FROM document_types WHERE code = 'scheduled_vacation' \gset

-- Тестовый объект: заявка на отпуск без поля days_count (параметры не пройдут контроль)
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT :vac, u.employee_id, 'Черновик', u.id FROM users u WHERE u.id = :emp
RETURNING id AS req \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:req, 'start_date', '2026-12-01'), (:req, 'end_date', '2026-12-14');

SELECT * FROM ins_process(:t1, :req, :emp);
SELECT id_process AS pr FROM process WHERE id_prod = :req \gset
\echo '--- Повторное объявление: o_res = -2 (ограничение N = 1)'
SELECT * FROM ins_process(:t1, :req, :emp);
SELECT * FROM process WHERE id_process = :pr;

\echo '=== 5. Исполнение процесса ==='
SELECT id_dec AS d_submit FROM type_decision WHERE code = 'submit' \gset
SELECT id_dec AS d_take FROM type_decision WHERE code = 'take' \gset
SELECT id_dec AS d_return FROM type_decision WHERE code = 'return' \gset
SELECT id_dec AS d_order FROM type_decision WHERE code = 'make_order' \gset
SELECT id_dec AS d_approve FROM type_decision WHERE code = 'approve' \gset
SELECT id_dec AS d_complete FROM type_decision WHERE code = 'complete' \gset

\echo '--- Тест 5.1. Решения, доступные сотруднику и кадровику в состоянии «Черновик»'
SELECT 'employee' AS who, * FROM available_decisions(:pr, :emp);
SELECT 'hr' AS who, * FROM available_decisions(:pr, :hr);
\echo '--- Тест 5.2. Недопустимое решение «Утвердить» в «Черновике»: o_res = -3'
SELECT * FROM make_decision(:pr, :d_approve, :emp);
\echo '--- Тест 5.3. Отправка без количества дней: CHECK_ALL_PAR = 0, o_res = 0'
SELECT check_all_par(:pr) AS check_all_par;
SELECT * FROM make_decision(:pr, :d_submit, :emp);
\echo '--- Тест 5.4. Значение вне ограничения (400 > 365): o_res = 0'
INSERT INTO request_fields (request_id, field_name, field_value) VALUES (:req, 'days_count', '400');
SELECT check_all_par(:pr) AS check_all_par;
SELECT * FROM make_decision(:pr, :d_submit, :emp);
\echo '--- Тест 5.5. Корректное значение: переход «Черновик» -> «Отправлена»'
UPDATE request_fields SET field_value = '14' WHERE request_id = :req AND field_name = 'days_count';
SELECT check_all_par(:pr) AS check_all_par;
SELECT * FROM make_decision(:pr, :d_submit, :emp, 'Прошу согласовать');
\echo '--- Тест 5.6. Сотрудник пытается взять заявку на проверку: o_res = -2 (нет доступа к состоянию «Отправлена»)'
SELECT 'employee' AS who, * FROM available_decisions(:pr, :emp);
SELECT * FROM make_decision(:pr, :d_take, :emp);
\echo '--- Тест 5.7. Кадры: взять на проверку, вернуть на доработку'
SELECT * FROM make_decision(:pr, :d_take, :hr);
SELECT * FROM make_decision(:pr, :d_return, :hr, 'Уточните даты');
\echo '--- Тест 5.8. Повторная отправка из «Возвращена на доработку» (вторая конъюнкция ДНФ)'
SELECT * FROM make_decision(:pr, :d_submit, :emp);
\echo '--- Тест 5.9. Сформировать приказ -> утверждение -> завершение'
SELECT * FROM make_decision(:pr, :d_order, :hr);
SELECT * FROM make_decision(:pr, :d_approve, :mng, 'Согласовано');
SELECT * FROM make_decision(:pr, :d_complete, :hr);
\echo '--- Тест 5.10. Решение в завершенном процессе: o_res = -1'
SELECT * FROM make_decision(:pr, :d_complete, :hr);

\echo '=== 6. Чтение траектории процесса ==='
SELECT * FROM read_trajectory(:pr);
SELECT id_process, id_type_pr, id_prod, d_beg, d_end FROM process WHERE id_process = :pr;

\echo '=== 7. Шаблон 2: документ о нетрудоспособности требует файл ==='
SELECT id AS sick FROM document_types WHERE code = 'sick_leave' \gset
SELECT id_dec AS d_accept FROM type_decision WHERE code = 'accept' \gset
INSERT INTO document_requests (document_type_id, employee_id, status, created_by)
SELECT :sick, u.employee_id, 'Черновик', u.id FROM users u WHERE u.id = :emp
RETURNING id AS req2 \gset
INSERT INTO request_fields (request_id, field_name, field_value) VALUES
    (:req2, 'sick_start_date', '2026-11-01'), (:req2, 'sick_end_date', '2026-11-07');
SELECT o_id_process AS pr2 FROM ins_process(find_type_process(:sick), :req2, :emp) \gset
\echo '--- Без файла: o_res = 0'
SELECT * FROM make_decision(:pr2, :d_submit, :emp);
INSERT INTO attached_files (request_id, file_name, file_path, uploaded_by)
VALUES (:req2, 'list.pdf', 'storage/uploads/list.pdf', :emp);
SELECT * FROM make_decision(:pr2, :d_submit, :emp);
\echo '--- «Сформировать приказ» в шаблоне 2 недопустимо: o_res = -3'
SELECT * FROM make_decision(:pr2, :d_order, :hr);
SELECT * FROM make_decision(:pr2, :d_take, :hr);
SELECT * FROM make_decision(:pr2, :d_accept, :hr);
SELECT * FROM read_trajectory(:pr2);

ROLLBACK;
