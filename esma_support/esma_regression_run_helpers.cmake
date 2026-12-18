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
    file(APPEND ${expdir}/mapl.yaml "\nmapl_graph_mode: graph\n")
    message(STATUS "Running ${case_name} with MAPL graph_mode=graph")
  endif()

  if(mapl_graph_mode STREQUAL "graph")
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
  else()
    execute_process(
      COMMAND ${MPIEXEC_EXECUTABLE} ${MPIEXEC_NUMPROC_FLAG} ${num_procs} ${MPIEXEC_PREFLAGS} ${MY_BINARY_DIR}/GEOS.x ${config_file}
      RESULT_VARIABLE CMD_RESULT
      WORKING_DIRECTORY ${expdir}
      COMMAND_ECHO STDOUT
    )
  endif()
  if(EXISTS ${expdir}/PET0.ESMF_LogFile)
    execute_process(COMMAND ${CMAKE_COMMAND} -E cat ${expdir}/PET0.ESMF_LogFile)
  endif()

  set(graph_refusals "")
  if(mapl_graph_mode STREQUAL "graph")
    set(geos_graph_log "${expdir}/geos_graph_mode.log")
    file(WRITE "${geos_graph_log}" "${GEOS_STDOUT}\n${GEOS_STDERR}")
    execute_process(
      COMMAND "${MAPL_PYTHON}" -c [=[
import re
import sys
from pathlib import Path

REFUSAL_PATTERNS = [
    re.compile(r"GraphBuilder:\s+no registered extension provider for mismatched characteristic\b"),
    re.compile(r"GraphBuilder:\s+connection conflict\b"),
    re.compile(r"GraphBuilder:\s+no ordinary-match export found for unresolved import\b"),
    re.compile(r"GraphBuilder:\s+\S+\s+step failed with rc=\S+\s+-\s+continuing without graph representation"),
    re.compile(r"GraphBuilder:\s+wildcard import\b.*\bis unresolved:"),
    re.compile(r"GraphBuilder:\s+.*\bhas a connection still waiting on a DEFERRED characteristic at freeze\b"),
    re.compile(r"GraphBuilder:\s+no Transform for mismatched characteristic\b"),
]

seen = set()
matches = []
for arg in sys.argv[1:]:
    log_path = Path(arg)
    if not log_path.is_file():
        continue
    for raw_line in log_path.read_text(encoding="utf-8", errors="replace").splitlines():
        if any(pat.search(raw_line) for pat in REFUSAL_PATTERNS):
            idx = raw_line.find("GraphBuilder:")
            key = raw_line[idx:].strip() if idx != -1 else raw_line.strip()
            if key not in seen:
                seen.add(key)
                matches.append(raw_line.strip())

if matches:
    sys.stdout.write("\n".join(matches))
]=] "${geos_graph_log}" "${expdir}/warnings_and_errors.log"
      RESULT_VARIABLE scan_result
      OUTPUT_VARIABLE graph_refusals
      ERROR_VARIABLE scan_error
    )
    if(NOT scan_result STREQUAL "0")
      message(FATAL_ERROR
        "Could not scan logs for graph refusals in ${expdir}: ${scan_error}")
    endif()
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
      message(FATAL_ERROR "Files differ: ${fname}\n${CMP_OUTPUT}")
    endif()
  endforeach()
endfunction()
