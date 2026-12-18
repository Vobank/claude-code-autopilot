Implement the `calc` package in this repository, in Python 3 (standard library only), in four milestones. Each one
builds on the one before. Package `calc` must export `CalcError`, `tokenize`, `parse`, `evaluate` and `Session`.
`CalcError(ValueError)` has an attribute `pos`: the 0-based index in the input text where the problem is
(`None` when it has no place).

**Milestone 1, `tokenize(text) -> list[tuple]`.** Tokens are `(kind, value)`: `("num", v)` for digits with an
optional fractional part (`\d+(\.\d+)?`; `int` when there is no `.`, else `float`), `("name", s)` for
`[A-Za-z_][A-Za-z0-9_]*`, and `("op", c)` for one of `+ - * / ^ ( ) = ;`. Spaces and tabs are skipped. Any other
character (so also `.5` and `3.`: the `.` is the bad character) raises `CalcError` with `pos` at that character.

**Milestone 2, `parse(text)` -> tree of tuples.** Grammar: `expr = term (("+"|"-") term)*`;
`term = unary (("*"|"/") unary)*`; `unary = "-" unary | power`; `power = atom ("^" unary)?`;
`atom = num | name | "(" expr ")"`. So `^` binds tighter than unary minus on its left (`-2^2` is `-(2^2)`) and is right
associative (`2^3^2` is `2^(3^2)`), `2^-1` is allowed, `+` and `-` and `*` and `/` are left associative. Nodes:
`("num", v)`, `("var", name)`, `("neg", x)`, and `(op, left, right)` for `+ - * / ^` with `op` the character.
Parentheses leave no node. `parse` knows only expressions: `=` and `;` are errors. Empty input, a missing operand
or `)`, a stray token or text left over raises `CalcError`; `pos` is the index where the offending token starts, or
`len(text)` when the input ended too early. Tokenizer errors pass through.

**Milestone 3, `evaluate(text, env=None) -> int | float`.** `env` maps names to numbers and is never changed.
`+ - *` on two ints give an int, any float makes a float. `/` gives an int when both are ints and the division is
exact, else a float. `^` gives an int for an int base and a non-negative int exponent, else a float. An unknown
name, a division by zero (also `0^-1`) and a result that is not a real number (such as `(-8)^0.5`) raise `CalcError`
(message contains the unknown name, or `division by zero`, or `not a real number`); `pos` may be `None`.

**Milestone 4, `Session`.** `Session().run(line)` evaluates a line of statements separated by `;`. A statement is
an expression or an assignment `name = expression` (the right side is an expression, so `a = b = 1` is an error).
It returns the value of the last statement, or `None` for a line without statements (empty statements are
skipped). Names are kept in `session.vars` (a dict) between calls. `ans` holds the value of the last statement that
had a value, from any line; it is unset before the first one and cannot be assigned. A line that raises `CalcError`
changes nothing: no variable, no `ans`, no history. `session.history` is a list of `(line, value)` for every
successful line that returned a value. A statement may use the variables set by the statements before it in the same line.
