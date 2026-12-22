using System.Collections.ObjectModel;

namespace GNative.Desktop.ViewModels;

/// <summary>The list's entries. Single inserts and removals tell the view exactly what changed; <see cref="ReplaceAll"/> is one reset.</summary>
public sealed class EntryList : ObservableCollection<ThreadListEntry>
{
    public EntryList()
    {
    }

    public EntryList(IEnumerable<ThreadListEntry> items)
        : base(items)
    {
    }

    /// <summary>Swaps the whole content with a single "reset" notification (not one per row).</summary>
    public void ReplaceAll(IEnumerable<ThreadListEntry> items)
    {
        ArgumentNullException.ThrowIfNull(items);
        Items.Clear();
        foreach (var item in items)
        {
            Items.Add(item);
        }

        OnPropertyChanged(new System.ComponentModel.PropertyChangedEventArgs(nameof(Count)));
        OnPropertyChanged(new System.ComponentModel.PropertyChangedEventArgs("Item[]"));
        OnCollectionChanged(new System.Collections.Specialized.NotifyCollectionChangedEventArgs(System.Collections.Specialized.NotifyCollectionChangedAction.Reset));
    }
}
