"""Prints the token from the checker's report, or fails."""
import re
import sys

found = re.search(r"generated token: (\S+)", open(sys.argv[1]).read())
print(found[1]) if found else sys.exit("no token")
