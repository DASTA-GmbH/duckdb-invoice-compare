#include "duckdb/main/extension/extension_loader.hpp"
#include "duckdb/parser/parsed_data/create_macro_info.hpp"
#include "duckdb/parser/parser.hpp"
#include "duckdb/parser/statement/create_statement.hpp"
#include "macro.hpp"

extern "C" {
DUCKDB_CPP_EXTENSION_ENTRY(invoice_compare, loader) {
	// Only the embedded definition is parsed. The caller supplies table names
	// to query_table as macro arguments, never as fragments of a SQL string.
	auto parser = duckdb::Parser::GetBuiltinParser();
	parser.ParseQuery(INVOICE_COMPARE_SQL);
	if (parser.statements.size() != 1 || parser.statements[0]->type != duckdb::StatementType::CREATE_STATEMENT) {
		throw duckdb::InternalException("Expected one invoice_compare definition");
	}
	auto &stmt = parser.statements[0]->Cast<duckdb::CreateStatement>();
	if (!stmt.info || stmt.info->type != duckdb::CatalogType::TABLE_MACRO_ENTRY) {
		throw duckdb::InternalException("Expected an invoice_compare table macro");
	}
	auto &macro = stmt.info->Cast<duckdb::CreateMacroInfo>();
	macro.SetQualification(duckdb::Identifier::InvalidCatalog(), duckdb::Identifier::DefaultSchema());
	macro.temporary = true;
	macro.internal = true;
	duckdb::FunctionDescription doc;
	doc.description = "Compare two sets of invoice lines by invoice_id and line_id, flagging offsetting net changes "
	                  "and incomplete comparisons.";
	doc.examples.emplace_back("SELECT * FROM invoice_compare('original_lines', 'revised_lines')");
	doc.parameter_names = {"old_table", "new_table"};
	macro.descriptions.push_back(std::move(doc));
	loader.RegisterFunction(macro);
}
}
