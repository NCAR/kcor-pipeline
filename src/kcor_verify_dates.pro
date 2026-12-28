; docformat = 'rst'


;+
; Expand a start/end date representing a range of days into an array of days.
;
; :Returns:
;   strarr(n_days)
;
; :Params:
;   start_date : in, required, type=string
;     start date (inclusive) in the form "YYYYMMDD"
;   end_date : in, required, type=string
;     end date (inclusive) in the form "YYYYMMDD"
;
; :Keywords:
;   count : out, optional, type=integer
;     set to a named variable to retrieve the number of days returned
;-
function kcor_verify_dates_expandrange, start_date, end_date, count=n_days
  compile_opt strictarr

  start_parts = kcor_decompose_date(start_date)
  start_jd = julday(start_parts[1], start_parts[2], start_parts[0], 0, 0, 0.0D)
  end_parts = kcor_decompose_date(end_date)
  end_jd = julday(end_parts[1], end_parts[2], end_parts[0], 0, 0, 0.0D)

  n_days = long(end_jd - start_jd) + 1L
  days = strarr(n_days)

  for d = 0L, n_days - 1L do begin
    caldat, start_jd + d, month, day, year
    days[d] = string(year, month, day, format='(%"%04d%02d%02d")')
  endfor

  return, days
end


;+
; Verify the processing handled all the data, archived it, and completed for a
; set of dates.
;
; :Params:
;   date_expression : in, required, type=string
;     date(s) to verify, with commas separating dates or ranges (with hyphens
;     separating begin/end dates)
;
; :Keywords:
;   config_filename : in, required, type=string
;     full path filename of configuration file
;-
pro kcor_verify_dates, date_expression, config_filename=config_filename
  compile_opt strictarr
  on_error, 2

  mg_log, name='kcor/verify', logger=logger
  logger->setProperty, format='%(time)s %(levelshortname)s: %(message)s'

  ranges = strsplit(date_expression, ',', /extract, count=n_ranges)

  failed_days = list()

  divider = string(bytarr(35) + (byte('-'))[0])

  for r = 0L, n_ranges - 1L do begin
    endpts = strsplit(ranges[r], '-', /extract, count=n_endpts)
    case n_endpts of
      0: ; missing range expression, just skip
      1: begin
          kcor_verify, endpts[0], config_filename=config_filename, status=status
          if (status ne 0L) then failed_days->add, endpts[0]
          mg_log, name='kcor/verify', logger=logger
          logger->setProperty, format='%(time)s %(levelshortname)s: %(message)s'
          mg_log, divider, name='kcor/verify', /info
        end
      2: begin
          dates = kcor_verify_dates_expandrange(endpts[0], endpts[1], $
                                                count=n_dates)
          for d = 0L, n_dates - 1L do begin
            kcor_verify, dates[d], config_filename=config_filename, status=status
            if (status ne 0L) then failed_days->add, dates[d]

            mg_log, name='kcor/verify', logger=logger
            logger->setProperty, format='%(time)s %(levelshortname)s: %(message)s'
            mg_log, divider, name='kcor/verify', /info 
         endfor
        end
      else: message, 'invalid date expression syntax'
    endcase
  endfor

  n_failed_days = failed_days->count()
  mg_log, name='kcor/verify', logger=logger
  logger->setProperty, format='%(time)s %(levelshortname)s: %(message)s'
  if (n_failed_days gt 0L) then begin
    mg_log, 'failed days: %s', strjoin(failed_days->toArray(), ', '), $
            name='kcor/verify', /info
  endif else begin
    mg_log, 'no failed days', name='kcor/verify', /info
  endelse

  ; use the config file to get database login info

  config_spec_filename = filepath('kcor.spec.cfg', $
                                  subdir=['..', 'config'], $
                                  root=mg_src_root())

  options = mg_read_config(config_filename, spec=config_spec_filename)
  update_db = options->get('update', section='database')
  db_filename = options->get('config_filename', section='database')
  db_filename_section = options->get('config_section', section='database')

  if (keyword_set(update_db)) then begin
    ; create database object
    db = kcordbmysql(logger_name=console_logger)
    db->connect, config_filename=db_filename, $
                 config_section=db_filename_section

    ; check to make sure there are no dates that are processing
    sql_query = 'select process_id, status, mlso_numfiles.obs_day from kcor_process inner join mlso_numfiles on obsday_id=mlso_numfiles.day_id where status != "processed";'
    unprocessed_days = db->query(sql_query, count=n_unprocessed_days)
    for d = 0L, n_unprocessed_days - 1L do begin
      day = unprocessed_days[d]
      mg_log, 'process_id: %06d %10s status: %s', day.process_id, day.obs_day, day.status, $
              name=console_logger, /info
    endfor

    if (obj_valid(db)) then obj_destroy, db
  endif

  if (obj_valid(options)) then obj_destroy, options

  obj_destroy, failed_days
  mg_log, /quit
  exit, status=n_failed_days
end
