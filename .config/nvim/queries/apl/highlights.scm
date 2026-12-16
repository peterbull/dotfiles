(name) @variable

(comment) @comment @spell

(shebang) @keyword.directive

(string) @string

(escape_sequence) @string.escape

(number) @number

(zilde) @constant.builtin

(system_name) @constant.builtin

(namespace_reference) @module.builtin

(argument) @variable.parameter

(operand) @variable.parameter

(self_reference) @function.builtin

(primitive_function) @function.builtin

(primitive_operator) @operator

"←" @operator

"→" @keyword.return

[
  "⋄"
  ";"
] @punctuation.delimiter

[
  "("
  ")"
  "["
  "]"
  "{"
  "}"
] @punctuation.bracket

(guard
  ":" @keyword.conditional)

(error_guard
  "::" @keyword.exception)

(label
  name: (name) @label
  ":" @punctuation.delimiter)

(member
  name: (name) @property
  ":" @punctuation.delimiter)

(member_access
  "." @punctuation.delimiter)

(member_access
  member: (name) @variable.member)

(declaration
  name: (name) @variable.member)

(tradfn
  [
    "∇"
    "⍫"
  ] @keyword.function)

(function_header
  name: (name) @function)

(operator_signature
  name: (name) @function)

(operator_signature
  [
    left_operand: (name)
    right_operand: (name)
  ] @variable.parameter)

(function_header
  [
    result: (name)
    left: (name)
    right: (name)
  ] @variable.parameter)

(header_names
  (name) @variable.parameter)

(optional_names
  (name) @variable.parameter)

(assignment
  target: (name) @function
  value: (expression
    .
    (dfn)
    .))

(namespace_script
  name: (name) @module)

[
  (class_script
    name: (name) @type)
  (interface_script
    name: (name) @type)
]

(class_script
  ":" @punctuation.delimiter
  base: (expression
    (name) @type))

(system_command
  name: (command_name) @keyword.directive)

(user_command
  name: (command_name) @function.macro)

(command_arguments) @string.special

(directive_text) @string.special

[
  ":If"
  ":ElseIf"
  ":Else"
  ":EndIf"
  ":AndIf"
  ":OrIf"
  ":Select"
  ":Case"
  ":CaseList"
  ":EndSelect"
] @keyword.conditional

[
  ":For"
  ":In"
  ":InEach"
  ":EndFor"
  ":While"
  ":EndWhile"
  ":Repeat"
  ":EndRepeat"
  ":Until"
] @keyword.repeat

[
  ":Trap"
  ":EndTrap"
] @keyword.exception

[
  ":Return"
  ":Leave"
  ":Continue"
  ":GoTo"
] @keyword.return

[
  ":Using"
  ":Require"
  ":Include"
] @keyword.import

[
  ":Namespace"
  ":EndNamespace"
  ":Class"
  ":EndClass"
  ":Interface"
  ":EndInterface"
  ":Property"
  ":EndProperty"
] @keyword.type

[
  ":Field"
  ":Access"
  ":Implements"
  ":Base"
  ":Signature"
  ":Attribute"
] @keyword.modifier

[
  ":End"
  ":Hold"
  ":EndHold"
  ":With"
  ":EndWith"
  ":Disposable"
  ":EndDisposable"
  ":Section"
  ":EndSection"
] @keyword
