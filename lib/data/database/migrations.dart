import 'schema_v1.dart';
import 'schema_v2.dart';
import 'schema_v3.dart';
import 'schema_v4.dart';
import 'schema_v5.dart';
import 'schema_v6.dart';
import 'schema_v7.dart';
import 'schema_v8.dart';
import 'schema_v9.dart';
import 'schema_v10.dart';
import 'schema_v11.dart';
import 'schema_v12.dart';
import 'schema_v13.dart';
import 'schema_v14.dart';
import 'schema_v15.dart';
import 'schema_v16.dart';
import 'schema_v17.dart';
import 'schema_v18.dart';
import 'schema_v19.dart';
import 'schema_v20.dart';
import 'schema_v21.dart';
import 'schema_v22.dart';
import 'schema_v23.dart';
import 'schema_v24.dart';
import 'schema_v25.dart';
import 'schema_v26.dart';
import 'schema_v27.dart';
import 'schema_v28.dart';
import 'schema_v29.dart';
import 'schema_v30.dart';
import 'schema_v31.dart';
import 'schema_v32.dart';
import 'schema_v33.dart';
import 'schema_v34.dart';
import 'schema_v35.dart';
import 'schema_v36.dart';
import 'schema_v37.dart';
import 'schema_v38.dart';
import 'schema_v39.dart';
import 'schema_v40.dart';
import 'schema_v41.dart';

/// A forward-only schema change. Its position in [appMigrations] sets its
/// version: the first entry is version 1.
typedef Migration = List<String>;

/// Every migration, in order. Never edit a released entry; add a new one.
const List<Migration> appMigrations = [
  schemaV1,
  schemaV2,
  schemaV3,
  schemaV4,
  schemaV5,
  schemaV6,
  schemaV7,
  schemaV8,
  schemaV9,
  schemaV10,
  schemaV11,
  schemaV12,
  schemaV13,
  schemaV14,
  schemaV15,
  schemaV16,
  schemaV17,
  schemaV18,
  schemaV19,
  schemaV20,
  schemaV21,
  schemaV22,
  schemaV23,
  schemaV24,
  schemaV25,
  schemaV26,
  schemaV27,
  schemaV28,
  schemaV29,
  schemaV30,
  schemaV31,
  schemaV32,
  schemaV33,
  schemaV34,
  schemaV35,
  schemaV36,
  schemaV37,
  schemaV38,
  schemaV39,
  schemaV40,
  schemaV41,
];
