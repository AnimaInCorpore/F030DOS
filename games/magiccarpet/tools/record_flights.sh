#!/bin/sh
# The original's flights, all at the same time, then its pictures; a bit more than a minute.
# record_flights.sh DOSBOX ISO GAME FOLDER
here=$(dirname "$0"); status=0; jobs=
for a in "1 --seed 1" "2 --seed 2" "5 --seed 5" "9 --seed 9" "2 --seed 7 --walls"; do
    python3 -B "$here/record_flight.py" "$1" "$2" "$3" "$4" $a & jobs="$jobs $!"
done
for j in $jobs; do wait "$j" || status=1; done
jobs=
for a in 1 2 5 9; do
    python3 -B "$here/record_flight.py" "$1" "$2" "$3" "$4" $a --seed 3$a --ticks 400 --pictures 16 & jobs="$jobs $!"
done
for j in $jobs; do wait "$j" || status=1; done
exit $status
