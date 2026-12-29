# esma_regression_run_helpers.cmake
# Shared helper functions for component regression test run_case.cmake scripts.
# Included via include("${ESMA_REGRESSION_HELPERS}") at the top of each
# per-component run_case.cmake.

function(copy_directory source destination)
  if(EXISTS ${source})
    execute_process(COMMAND ${CMAKE_COMMAND} -E copy_directory ${source} ${destination})
  else()
    message(FATAL_ERROR "Source directory not found: ${source}")
  endif()
endfunction()

function(link_directory source destination)
  if(EXISTS ${source})
    execute_process(COMMAND ${CMAKE_COMMAND} -E create_symlink ${source} ${destination})
  else()
    message(FATAL_ERROR "Source directory not found: ${source}")
  endif()
endfunction()

function(copy_file source destination)
  if(EXISTS ${source})
    execute_process(COMMAND ${CMAKE_COMMAND} -E copy ${source} ${destination})
  else()
    message(FATAL_ERROR "Source file not found: ${source}")
  endif()
endfunction()

# Helper for check_graph_warning: sets <out_var> to <text> with every NUL byte
# replaced by <placeholder>. Regex matching only sees text up to the first NUL,
# which locates it; string(LENGTH/SUBSTRING/FIND) are NUL-safe. Text containing
# NULs is halved recursively so the cost stays close to linear in its size.
# Complete lines that cannot hold "GraphBuilder:" (required by every refusal
# pattern) are collapsed to a single newline to avoid per-NUL work on them;
# partial lines at the edges are kept since they may continue elsewhere.
function(_check_graph_warning_replace_nul out_var text placeholder)
  string(LENGTH "${text}" _len)
  string(REGEX MATCH "^.*" _prefix "${text}")
  string(LENGTH "${_prefix}" _prefix_len)
  if(_prefix_len EQUAL _len)
    set(${out_var} "${text}" PARENT_SCOPE)
    return()
  endif()

  string(FIND "${text}" "GraphBuilder:" _gb_pos)
  string(FIND "${text}" "\n" _first_nl)
  if(_gb_pos EQUAL -1 AND NOT _first_nl EQUAL -1)
    string(FIND "${text}" "\n" _last_nl REVERSE)
    string(SUBSTRING "${text}" 0 ${_first_nl} _head)
    math(EXPR _tail_start "${_last_nl} + 1")
    string(SUBSTRING "${text}" ${_tail_start} -1 _tail)
    _check_graph_warning_replace_nul(_head "${_head}" "${placeholder}")
    _check_graph_warning_replace_nul(_tail "${_tail}" "${placeholder}")
    set(${out_var} "${_head}\n${_tail}" PARENT_SCOPE)
    return()
  endif()

  if(_len GREATER 256)
    math(EXPR _half "${_len} / 2")
    string(SUBSTRING "${text}" 0 ${_half} _first)
    string(SUBSTRING "${text}" ${_half} -1 _second)
    _check_graph_warning_replace_nul(_first "${_first}" "${placeholder}")
    _check_graph_warning_replace_nul(_second "${_second}" "${placeholder}")
    set(${out_var} "${_first}${_second}" PARENT_SCOPE)
    return()
  endif()

  set(_result "")
  while(NOT _prefix_len EQUAL _len)
    string(APPEND _result "${_prefix}${placeholder}")
    math(EXPR _next "${_prefix_len} + 1")
    string(SUBSTRING "${text}" ${_next} -1 text)
    string(LENGTH "${text}" _len)
    string(REGEX MATCH "^.*" _prefix "${text}")
    string(LENGTH "${_prefix}" _prefix_len)
  endwhile()
  string(APPEND _result "${text}")
  set(${out_var} "${_result}" PARENT_SCOPE)
endfunction()

# check_graph_warning(<out_var> <log_file> [<log_file> ...])
# Scans the given log files for MAPL GraphBuilder refusal warnings and sets
# <out_var> in the caller's scope to the unique matching lines (stripped),
# joined with newlines. Missing files are skipped. Duplicates are detected on
# the text starting at "GraphBuilder:".
function(check_graph_warning out_var)
  # Whitespace (Python \s, ASCII) and non-word (not Python \w) classes.
  string(ASCII 9 10 11 12 13 28 29 30 31 32 _ws)
  set(_nw "[^A-Za-z0-9_]")
  set(_s "[${_ws}]")
  set(_S "[^${_ws}]")

  set(_patterns
    "GraphBuilder:${_s}+no registered extension provider for mismatched characteristic(${_nw}|$)"
    "GraphBuilder:${_s}+connection conflict(${_nw}|$)"
    "GraphBuilder:${_s}+no ordinary-match export found for unresolved import(${_nw}|$)"
    "GraphBuilder:${_s}+${_S}+${_s}+step failed with rc=${_S}+${_s}+-${_s}+continuing without graph representation"
    "GraphBuilder:${_s}+wildcard import${_nw}(.*${_nw})?is unresolved:"
    "GraphBuilder:${_s}+(.*${_nw})?has a connection still waiting on a DEFERRED characteristic at freeze(${_nw}|$)"
    "GraphBuilder:${_s}+no Transform for mismatched characteristic(${_nw}|$)"
  )

  # Placeholders so that ';', '[', ']' and '\' in log text don't disturb list
  # handling, plus one standing in for NUL bytes.
  string(ASCII 1 _semi_ph)
  string(ASCII 2 _lbr_ph)
  string(ASCII 3 _rbr_ph)
  string(ASCII 4 _nul_ph)
  string(ASCII 5 _bsl_ph)
  # Additional line separators recognized by Python's str.splitlines().
  string(ASCII 11 12 28 29 30 _extra_seps)

  set(_seen_keys "")
  set(_matches "")
  set(_have_match FALSE)
  foreach(_log_path IN LISTS ARGN)
    if(NOT EXISTS "${_log_path}" OR IS_DIRECTORY "${_log_path}")
      continue()
    endif()
    # Most CMake string commands stop at NUL bytes, so replace each NUL with a
    # placeholder (like NUL, neither whitespace nor a word character).
    file(READ "${_log_path}" _content)
    _check_graph_warning_replace_nul(_content "${_content}" "${_nul_ph}")

    string(REPLACE "\\" "${_bsl_ph}" _content "${_content}")
    string(REPLACE ";" "${_semi_ph}" _content "${_content}")
    string(REPLACE "[" "${_lbr_ph}" _content "${_content}")
    string(REPLACE "]" "${_rbr_ph}" _content "${_content}")
    string(REPLACE "\r\n" "\n" _content "${_content}")
    string(REPLACE "\r" "\n" _content "${_content}")
    string(REGEX REPLACE "[${_extra_seps}]" "\n" _content "${_content}")
    string(REPLACE "\n" ";" _lines "${_content}")

    foreach(_encoded_line IN LISTS _lines)
      # Every pattern requires "GraphBuilder:"; skip other lines cheaply.
      string(FIND "${_encoded_line}" "GraphBuilder:" _idx)
      if(_idx EQUAL -1)
        continue()
      endif()
      string(REPLACE "${_semi_ph}" ";" _line "${_encoded_line}")
      string(REPLACE "${_lbr_ph}" "[" _line "${_line}")
      string(REPLACE "${_rbr_ph}" "]" _line "${_line}")
      string(REPLACE "${_bsl_ph}" "\\" _line "${_line}")

      set(_is_refusal FALSE)
      foreach(_pattern IN LISTS _patterns)
        if(_line MATCHES "${_pattern}")
          set(_is_refusal TRUE)
          break()
        endif()
      endforeach()
      if(NOT _is_refusal)
        continue()
      endif()

      # Strip with Python's (ASCII) whitespace set, wider than string(STRIP).
      string(SUBSTRING "${_encoded_line}" ${_idx} -1 _key)
      string(REGEX REPLACE "${_s}+$" "" _key "${_key}")
      list(FIND _seen_keys "${_key}" _seen_idx)
      if(_seen_idx EQUAL -1)
        list(APPEND _seen_keys "${_key}")
        string(REGEX REPLACE "^${_s}+" "" _stripped_line "${_line}")
        string(REGEX REPLACE "${_s}+$" "" _stripped_line "${_stripped_line}")
        string(REPLACE "${_nul_ph}" "" _stripped_line "${_stripped_line}")
        if(NOT _have_match)
          set(_matches "${_stripped_line}")
          set(_have_match TRUE)
        else()
          string(APPEND _matches "\n${_stripped_line}")
        endif()
      endif()
    endforeach()
  endforeach()

  set(${out_var} "${_matches}" PARENT_SCOPE)
endfunction()

function(run_geos num_procs case_name expdir)
  if(EXISTS ${expdir}/mapl.yaml)
    set(config_file mapl.yaml)
  else()
    set(config_file cap.yaml)
  endif()

  set(mapl_graph_mode "$ENV{GEOS_REGRESSION_GRAPH_MODE}")
  if(mapl_graph_mode STREQUAL "")
    set(mapl_graph_mode "registry")
  endif()
  if(NOT mapl_graph_mode MATCHES "^(registry|graph)$")
    message(FATAL_ERROR
      "Invalid GEOS_REGRESSION_GRAPH_MODE '${mapl_graph_mode}': expected registry or graph")
  endif()
  if(mapl_graph_mode STREQUAL "graph")
    # MAPL reads the mode from `graph_mode:` under the top-level `mapl:` section.
    file(READ ${expdir}/${config_file} mapl_text)
    if(NOT mapl_text MATCHES "(^|\n)[ \t]+graph_mode:")
      if(mapl_text MATCHES "(^|\n)mapl:[ \t]*(#[^\n]*)?\n")
        # Indent like the first entry already under `mapl:` (skipping blank
        # and comment lines); 2 spaces if the section is empty.
        set(mapl_indent "  ")
        if(mapl_text MATCHES "(^|\n)mapl:[ \t]*(#[^\n]*)?\n(([ \t]*(#[^\n]*)?\n)*)( +)[^ \t\n#]")
          set(mapl_indent "${CMAKE_MATCH_6}")
        endif()
        string(REGEX REPLACE "(^|\n)(mapl:[ \t]*(#[^\n]*)?)\n" "\\1\\2\n${mapl_indent}graph_mode: graph\n" mapl_text "${mapl_text}")
      else()
        string(APPEND mapl_text "\nmapl:\n  graph_mode: graph\n")
      endif()
      file(WRITE ${expdir}/${config_file} "${mapl_text}")
    endif()
    message(STATUS "Running ${case_name} with MAPL graph_mode=graph")
  endif()

  execute_process(
    COMMAND ${MPIEXEC_EXECUTABLE} ${MPIEXEC_NUMPROC_FLAG} ${num_procs} ${MPIEXEC_PREFLAGS} ${MY_BINARY_DIR}/GEOS.x ${config_file}
    RESULT_VARIABLE CMD_RESULT
    OUTPUT_VARIABLE GEOS_STDOUT
    ERROR_VARIABLE GEOS_STDERR
    ECHO_OUTPUT_VARIABLE
    ECHO_ERROR_VARIABLE
    WORKING_DIRECTORY ${expdir}
    COMMAND_ECHO STDOUT
  )
  if(EXISTS ${expdir}/PET0.ESMF_LogFile)
    execute_process(COMMAND ${CMAKE_COMMAND} -E cat ${expdir}/PET0.ESMF_LogFile)
  endif()

  set(graph_refusals "")
  if(mapl_graph_mode STREQUAL "graph")
    set(geos_graph_log "${expdir}/geos_graph_mode.log")
    file(WRITE "${geos_graph_log}" "${GEOS_STDOUT}\n${GEOS_STDERR}")
    check_graph_warning(graph_refusals "${geos_graph_log}" "${expdir}/warnings_and_errors.log")
  endif()

  if(CMD_RESULT)
    if(graph_refusals)
      message(FATAL_ERROR
        "Error running ${case_name} (exit code ${CMD_RESULT}) with MAPL graph_mode=graph; graph refusal warning(s) detected:\n${graph_refusals}")
    endif()
    message(FATAL_ERROR "Error running ${case_name}")
  endif()
  if(graph_refusals)
    message(FATAL_ERROR
      "Graph refusal warning(s) detected in ${case_name} with MAPL graph_mode=graph:\n${graph_refusals}")
  endif()
endfunction()

function(copy_restarts root_dir expdir)
  file(GLOB checkpoint_subdirs LIST_DIRECTORIES true ${root_dir}/checkpoints/*)
  foreach(ckpt_dir IN LISTS checkpoint_subdirs)
    get_filename_component(ckpt_name ${ckpt_dir} NAME)
    if(IS_DIRECTORY ${ckpt_dir} AND NOT ckpt_name STREQUAL "last")
      copy_directory(${ckpt_dir} ${expdir}/checkpoints/${ckpt_name})
    endif()
  endforeach()
endfunction()

function(_filter_nccmp_unknown_long_name output remaining_out ignored_count_out)
  string(REGEX MATCHALL "[^\r\n]+" _lines "${output}")
  set(_remaining "")
  set(_ignored_count 0)
  foreach(_line IN LISTS _lines)
    if(_line MATCHES "^DIFFER : LENGTHS : ATTRIBUTE : long_name : VARIABLE : [^:]+ : 7 <> [0-9]+ : VALUES : \"unknown\" : \".*\"$"
       OR _line MATCHES "^DIFFER : VARIABLE : [^:]+ : ATTRIBUTE : long_name : VALUES : \"unknown\" <> \".*\"$")
      math(EXPR _ignored_count "${_ignored_count} + 1")
    else()
      list(APPEND _remaining "${_line}")
    endif()
  endforeach()
  string(JOIN "\n" _remaining_str ${_remaining})
  set(${remaining_out} "${_remaining_str}" PARENT_SCOPE)
  set(${ignored_count_out} "${_ignored_count}" PARENT_SCOPE)
endfunction()

function(compare_results baseline_dir current_dir)
  cmake_parse_arguments(COMPARE "NANS_ARE_EQUAL;NAN_ARE_EQUAL" "TOLERANCE" "EXCLUDE_VARS" ${ARGN})
  if(COMPARE_NAN_ARE_EQUAL)
    set(COMPARE_NANS_ARE_EQUAL TRUE)
  endif()
  if(NOT COMPARE_TOLERANCE AND COMPARE_UNPARSED_ARGUMENTS)
    list(LENGTH COMPARE_UNPARSED_ARGUMENTS _unparsed_len)
    if(_unparsed_len EQUAL 1)
      set(COMPARE_TOLERANCE "${COMPARE_UNPARSED_ARGUMENTS}")
    endif()
  endif()
  if(NOT COMPARE_TOLERANCE AND DEFINED REGRESSION_TOLERANCE)
    set(COMPARE_TOLERANCE "${REGRESSION_TOLERANCE}")
  elseif(NOT COMPARE_TOLERANCE AND DEFINED TOLERANCE)
    set(COMPARE_TOLERANCE "${TOLERANCE}")
  endif()

  if(NOT COMPARE_NANS_ARE_EQUAL)
    if(DEFINED REGRESSION_NANS_ARE_EQUAL AND REGRESSION_NANS_ARE_EQUAL)
      set(COMPARE_NANS_ARE_EQUAL TRUE)
    elseif(DEFINED NANS_ARE_EQUAL AND NANS_ARE_EQUAL)
      set(COMPARE_NANS_ARE_EQUAL TRUE)
    endif()
  endif()

  if(NOT COMPARE_EXCLUDE_VARS AND DEFINED REGRESSION_EXCLUDE_VARS)
    set(COMPARE_EXCLUDE_VARS "${REGRESSION_EXCLUDE_VARS}")
  elseif(NOT COMPARE_EXCLUDE_VARS AND DEFINED EXCLUDE_VARS)
    set(COMPARE_EXCLUDE_VARS "${EXCLUDE_VARS}")
  endif()

  find_program(NCCMP_EXECUTABLE nccmp)
  if(NCCMP_EXECUTABLE)
    set(COMPARE_COMMAND ${NCCMP_EXECUTABLE} -dmfgsB)
    if(COMPARE_NANS_ARE_EQUAL)
      list(APPEND COMPARE_COMMAND --nans-are-equal)
    endif()
    if(COMPARE_TOLERANCE)
      list(APPEND COMPARE_COMMAND --tolerance ${COMPARE_TOLERANCE})
    endif()
    if(COMPARE_EXCLUDE_VARS)
      list(JOIN COMPARE_EXCLUDE_VARS "," _exclude_vars_csv)
      list(APPEND COMPARE_COMMAND --exclude=${_exclude_vars_csv})
    endif()
  else()
    set(COMPARE_COMMAND cmp)
  endif()

  file(GLOB baseline_files ${baseline_dir}/*.nc)
  foreach(baseline_file IN LISTS baseline_files)
    get_filename_component(fname ${baseline_file} NAME)
    message(STATUS "Comparing ${fname}")
    execute_process(
      COMMAND ${COMPARE_COMMAND} ${baseline_file} ${current_dir}/${fname}
      RESULT_VARIABLE CMP_RESULT
      OUTPUT_VARIABLE CMP_OUTPUT
      ERROR_VARIABLE CMP_OUTPUT
    )
    if(CMP_RESULT)
      if(NCCMP_EXECUTABLE)
        _filter_nccmp_unknown_long_name("${CMP_OUTPUT}" _remaining_diff _ignored_long_name_count)
        if(_ignored_long_name_count GREATER 0 AND NOT _remaining_diff)
          message(STATUS "Ignoring ${_ignored_long_name_count} long_name attribute difference(s) where baseline value is \"unknown\" in ${fname}")
        else()
          if(_ignored_long_name_count GREATER 0)
            message(FATAL_ERROR "Files differ: ${fname} (after ignoring ${_ignored_long_name_count} baseline \"unknown\" long_name difference(s))\n${_remaining_diff}")
          else()
            message(FATAL_ERROR "Files differ: ${fname}\n${CMP_OUTPUT}")
          endif()
        endif()
      else()
        message(FATAL_ERROR "Files differ: ${fname}\n${CMP_OUTPUT}")
      endif()
    endif()
  endforeach()
endfunction()
