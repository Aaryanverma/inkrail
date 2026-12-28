using System.Text.Json;
using Inkrail.Windows;

// One invocation represents one launch of the existing managed host.
var library = new Library(args.Single());
var replies = new List<object?> { library.Boot() };
using var commands = JsonDocument.Parse(Console.OpenStandardInput());
foreach (var command in commands.RootElement.EnumerateArray())
    replies.Add(library.Dispatch(command[0].GetString()!, command[1]));
JsonSerializer.Serialize(Console.OpenStandardOutput(), replies);
