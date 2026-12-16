[
  (source_file)
  (dfn)
  (tradfn)
  (namespace_script)
  (class_script)
  (interface_script)
] @local.scope

(function_header
  name: (name) @local.definition.function)

(operator_signature
  name: (name) @local.definition.function)

(operator_signature
  [
    left_operand: (name)
    right_operand: (name)
  ] @local.definition.parameter)

(function_header
  [
    result: (name)
    left: (name)
    right: (name)
  ] @local.definition.parameter)

(header_names
  (name) @local.definition.parameter)

(optional_names
  (name) @local.definition.parameter)

(locals
  (name) @local.definition.var)

(assignment
  target: (name) @local.definition.function
  value: (expression
    .
    (dfn)
    .))

(assignment
  target: (name) @local.definition.var)

(strand
  (name) @local.definition.var)

(declaration
  name: (name) @local.definition.field)

(for_statement
  variable: (name) @local.definition.var)

(label
  name: (name) @local.definition)

(namespace_script
  name: (name) @local.definition.namespace)

[
  (class_script
    name: (name) @local.definition.type)
  (interface_script
    name: (name) @local.definition.type)
]

(name) @local.reference
