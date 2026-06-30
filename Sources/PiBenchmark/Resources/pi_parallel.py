#!/usr/bin/env python3
"""Machin-formula pi, parallelized with EVEN load across CPU cores.

pi/4 = 4*arctan(1/5) - arctan(1/239)
arctan(1/x) = sum_{k>=0} (-1)^k / ((2k+1) * x^(2k+1))
"""

import multiprocessing as mp
import signal
import sys

if hasattr(sys, "set_int_max_str_digits"):
    sys.set_int_max_str_digits(0)


def _terminate_workers(signum, frame):
    for child in mp.active_children():
        child.terminate()
    sys.exit(128 + signum)


def _atan_worker(args):
    """One worker owns the strided index set {wid, wid+W, wid+2W, ...}.

    Because indices are interleaved (not contiguous blocks), every worker
    handles a mix of cheap and expensive terms -> even load. Each step is
    one big-int multiply + one big-int divide (no O(exponent) inner loop).
    """
    x, scale, term_limit, wid, num_workers = args
    step = pow(x, 2 * num_workers)
    power = pow(x, 2 * wid + 1)
    total = 0
    k = wid
    while k < term_limit:
        term = scale // ((2 * k + 1) * power)
        if term == 0:
            break
        total += term if k % 2 == 0 else -term
        power *= step
        k += num_workers
    return total


def _atan_parallel(x, scale, term_limit, workers):
    workers = max(1, workers)
    jobs = [(x, scale, term_limit, wid, workers) for wid in range(workers)]
    with mp.Pool(processes=workers) as pool:
        return sum(pool.map(_atan_worker, jobs))


def pi_digits(digits, workers):
    extra = max(20, digits // 5)
    scale = 10 ** (digits + extra)
    term_limit = digits + extra + 64

    a5 = _atan_parallel(5, scale, term_limit, workers)
    a239 = _atan_parallel(239, scale, term_limit, workers)

    value = 4 * (4 * a5 - a239)
    text = str(value)
    return text[0] + "." + text[1 : digits + 1]


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, _terminate_workers)
    signal.signal(signal.SIGINT, _terminate_workers)
    digits = int(sys.argv[1])
    cores = int(sys.argv[2]) if len(sys.argv) > 2 else mp.cpu_count()
    print(pi_digits(digits, cores))