nextflow.enable.dsl=2

targetDir = "${params.rootDir}/target/nextflow"

include { multiple_values } from "$targetDir/multiple_values/main.nf"

workflow base {
  Channel.of([
    "foo",
    [
      strings: ["a", "b", "c"],
      single_string: "only",
      integers: [1, 2, 3],
      doubles: [1.5, 2.5],
      booleans: [true, false],
      outputs: ['$id.out_*.txt']
    ]
  ])
  | multiple_values
  | view{ tup -> "DEBUG_PARAMS: [${tup[0]}, ${tup[1].output}]" }
  | view{ tup -> "DEBUG_OUTPUTS: [${tup[0]}, ${tup[1].outputs.collect{ it.name }.sort()}]" }
}
